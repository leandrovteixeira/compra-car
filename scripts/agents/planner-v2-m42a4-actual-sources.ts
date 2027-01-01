import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

type Sql = (q: string) => Promise<string>;
type Column = {
  table_name: string;
  column_name: string;
  sql_type: string;
  not_null: boolean;
  default_expr: string | null;
  identity_kind: string;
};
type Definition = { signature: string; name: string; definition: string };
const literal = (s: string) => "'" + s.replaceAll("'", "''") + "'";
const identifier = (s: string) => '"' + s.replaceAll('"', '""') + '"';
const fixture = async (name: string) =>
  JSON.parse(await readFile(new URL('./test/fixtures/' + name, import.meta.url), 'utf8'));

/** Hydrates only disposable fixtures with the observed QA sources, never operational SQL. */
export async function loadM44ActualSources(sql: Sql, mode: 'MISSING_COMPATIBILITY') {
  const financialSql =
    "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by id),'')) from public.agent_spend_reservations r";
  const financialBefore = await sql(financialSql);
  const schema = (await fixture('planner-v2-m42a4-native-schema.json')) as {
    columns: Column[];
    extra: { kind: string; name: string; definition: string }[];
  };
  const types = await fixture('planner-v2-m42a4-native-types-acl.json');
  const sources = (await fixture('planner-v2-m42a4-native-producers.json')) as {
    roots: string[];
    functions: Definition[];
  };
  const privileges = await fixture('planner-v2-m42a4-native-function-acl.json');
  const worker = await fixture('planner-v2-m42a4-worker-rpc-closure.json');
  const failureRoots = await fixture('planner-v2-m42a4-fipe-failure-roots.json');
  worker.functions.push(...failureRoots.functions);
  const workerSchema = await fixture('planner-v2-m42a4-worker-schema.json');
  schema.columns = [
    ...new Map<string, Column>(
      [...schema.columns, ...workerSchema.columns].map((c: Column) => [
        c.table_name + '.' + c.column_name,
        c,
      ]),
    ).values(),
  ];
  sources.functions = [
    ...new Map<string, Definition>(
      [...sources.functions, ...worker.functions].map((d: Definition) => [d.signature, d]),
    ).values(),
  ];
  privileges.functions = [
    ...new Map(
      [...privileges.functions, ...worker.functions].map((d: Definition) => [d.signature, d]),
    ).values(),
  ];
  const protectedTables = new Set([
    'agent_jobs',
    'agent_spend_reservations',
    'agent_spend_budgets',
    'qa_execution_policy_revisions',
    'qa_financial_baseline',
    'qa_openai_send_decisions',
    'qa_budget_policy',
    'agent_ai_usage_events',
  ]);
  const generated = new Set(
    types.generated.map(
      (r: { table_name: string; column_name: string }) => r.table_name + '.' + r.column_name,
    ),
  );
  for (const c of workerSchema.columns as (Column & { generated: string })[])
    if (c.generated) generated.add(c.table_name + '.' + c.column_name);
  const byTable = new Map<string, Column[]>();
  for (const c of schema.columns)
    byTable.set(c.table_name, [...(byTable.get(c.table_name) ?? []), c]);
  const statements: string[] = ['set check_function_bodies=off;'];
  for (const e of types.enums as { name: string; labels: string[] }[])
    statements.push(
      `do $t$ begin if to_regtype('public.${e.name}') is null then create type public.${identifier(e.name)} as enum(${e.labels.map(literal).join(',')});end if;end $t$;`,
    );
  for (const [name, columns] of byTable) {
    if (protectedTables.has(name)) continue;
    const defs = columns.map((c) => identifier(c.column_name) + ' ' + c.sql_type);
    statements.push(`create table if not exists public.${identifier(name)}(${defs.join(',')});`);
    for (const c of columns) {
      statements.push(
        `alter table public.${identifier(name)} add column if not exists ${identifier(c.column_name)} ${c.sql_type};`,
      );
      if (c.identity_kind === 'a' || c.identity_kind === 'd')
        statements.push(`do $identity$ declare n bigint;begin
          if (select attidentity='' from pg_attribute where attrelid='public.${name}'::regclass and attname=${literal(c.column_name)} and not attisdropped) then
            alter table public.${identifier(name)} alter column ${identifier(c.column_name)} set not null;
            alter table public.${identifier(name)} alter column ${identifier(c.column_name)} drop default;
            alter table public.${identifier(name)} alter column ${identifier(c.column_name)} add generated ${c.identity_kind === 'a' ? 'always' : 'by default'} as identity;
            select max(${identifier(c.column_name)}) into n from public.${identifier(name)};
            perform setval(pg_get_serial_sequence('public.${name}',${literal(c.column_name)}),greatest(coalesce(n,1),1),n is not null);
          end if;end $identity$;`);
      // Existing financial rows and snapshot-derived fields are never rewritten by schema hydration.
      if (
        !generated.has(name + '.' + c.column_name) &&
        c.default_expr &&
        !c.default_expr.includes('nextval(')
      )
        statements.push(
          `alter table public.${identifier(name)} alter column ${identifier(c.column_name)} set default ${c.default_expr};`,
        );
    }
  }
  await sql(statements.join('\n'));
  const constraints = await fixture('planner-v2-m42a4-worker-constraints.json');
  const keys = await fixture('planner-v2-m42a4-worker-keys.json');
  constraints.constraints = [
    ...new Map(
      [...constraints.constraints, ...keys.constraints].map(
        (c: { table_name: string; name: string }) => [c.table_name + '.' + c.name, c],
      ),
    ).values(),
  ].filter((c: { table_name: string }) => !protectedTables.has(c.table_name));
  await sql(
    (
      constraints.constraints as {
        table_name: string;
        name: string;
        kind: string;
        definition: string;
      }[]
    )
      .map(
        (c) => `do $constraint$ begin
    if not exists(select from pg_constraint where conrelid=to_regclass(${literal('public.' + c.table_name)}) and conname=${literal(c.name)})
      ${c.kind === 'p' ? `and not exists(select from pg_constraint where conrelid=to_regclass(${literal('public.' + c.table_name)}) and contype='p')` : ''}
    then alter table public.${identifier(c.table_name)} add constraint ${identifier(c.name)} ${c.definition};end if;end $constraint$;`,
      )
      .join('\n'),
  );
  const definitions = [
    "set check_function_bodies=off;select set_config('m44.installed_count','0',false);",
  ];
  for (const [i, d] of sources.functions.entries()) {
    // The financial fixture predates this shared admission wrapper. Restore its observed body;
    // retain the current contract/preflight implementations and every original closed permit.
    const replacement = [
      'qa_s28_job_start_allowed',
      'qa_runtime_job_contract',
      'qa_runtime_job_lane',
      'qa_runtime_planning_policy',
    ].includes(d.name)
      ? 'true'
      : `oid_value is null or pg_get_functiondef(oid_value) like '%UNEXERCISED_LEGACY_PATH_%'`;
    // The V1 spy is removed explicitly by the rollback rehearsal, never implicitly here.
    if (d.name === 'claim_next_agent_job') continue;
    definitions.push(`do $install$ declare oid_value regprocedure:=to_regprocedure(${literal('public.' + d.signature)});begin
   if ${replacement} then execute $source${i}$${d.definition}$source${i}$;perform set_config('m44.installed_count',(current_setting('m44.installed_count')::integer+1)::text,false);end if;
   end $install$;`);
  }
  definitions.push("select current_setting('m44.installed_count');");
  const installed = Number((await sql(definitions.join('\n'))).trim().split(/\r?\n/u).at(-1));
  await sql(`do $overload$ declare d text;begin
    if to_regprocedure('public.qa_s28i_candidate(text,text,text)') is not null and to_regprocedure('public.qa_s28i_candidate(text,text,text,uuid)') is not null then
      d:=pg_get_functiondef('public.qa_s28i_candidate(text,text,text)'::regprocedure);
      if position('cert_source_fixture' in d)>0 then drop function public.qa_s28i_candidate(text,text,text);end if;
    end if;end $overload$;`);
  for (const d of schema.extra.filter((x) => x.kind === 'FUNCTION')) await sql(d.definition);
  const actualViews = await fixture('planner-v2-m42a4-worker-views.json');
  // Restore the observed enum before its real period view; a text stand-in is not equivalent.
  await sql(`do $type$ begin
    if exists(select from information_schema.columns where table_schema='public' and table_name='product_public_prices' and column_name='status' and udt_name<>'pricing_workflow_status') then
      alter table public.product_public_prices alter column status drop default;
      alter table public.product_public_prices alter column status type public.pricing_workflow_status using status::text::public.pricing_workflow_status;
      alter table public.product_public_prices alter column status set default 'draft'::public.pricing_workflow_status;
    end if;end $type$;`);
  for (const view of actualViews.views as {
    name: string;
    definition: string;
    anon: boolean;
    authenticated: boolean;
    service_role: boolean;
  }[]) {
    if ((await sql(`select to_regclass(${literal('public.' + view.name)}) is null`)) !== 't')
      continue;
    await sql(`create view public.${identifier(view.name)} as ${view.definition}`);
    for (const role of ['anon', 'authenticated', 'service_role'] as const)
      if (view[role]) await sql(`grant select on public.${identifier(view.name)} to ${role}`);
  }
  const grants: string[] = [];
  for (const p of privileges.functions as {
    signature: string;
    anon: boolean;
    authenticated: boolean;
    service_role: boolean;
  }[]) {
    grants.push(`do $acl$ begin if to_regprocedure(${literal('public.' + p.signature)}) is not null then
   revoke all on function public.${p.signature} from public,anon,authenticated,service_role;
   ${(['anon', 'authenticated', 'service_role'] as const)
     .filter((role) => p[role])
     .map((role) => `grant execute on function public.${p.signature} to ${role};`)
     .join('\n')}
   end if;end $acl$;`);
  }
  await sql(grants.join('\n'));
  // Direct FIPE run persistence uses these observed service-role privileges, not postgres.
  const tableGrants: string[] = [];
  for (const p of types.tableAcl as {
    table_name: string;
    can_select: boolean;
    can_insert: boolean;
    can_update: boolean;
    can_delete: boolean;
  }[]) {
    const allowed = [
      p.can_select && 'select',
      p.can_insert && 'insert',
      p.can_update && 'update',
      p.can_delete && 'delete',
    ].filter(Boolean);
    if (allowed.length)
      tableGrants.push(
        `grant ${allowed.join(',')} on public.${identifier(p.table_name)} to service_role;`,
      );
  }
  await sql(tableGrants.join('\n'));
  await sql("notify pgrst,'reload schema';");
  assert.equal(
    await sql(financialSql),
    financialBefore,
    'SOURCE_HYDRATION_CHANGED_FINANCIAL_HISTORY',
  );
  return {
    version: 'M44_ACTUAL_SOURCE_HYDRATION_V1',
    mode,
    capturedFunctions: sources.functions.length,
    installed,
    financialTablesUnchanged: true,
    qaConnections: 0,
    limitation:
      'Observed function sources and structural fixtures only; not a QA database clone or a deployment.',
  };
}
