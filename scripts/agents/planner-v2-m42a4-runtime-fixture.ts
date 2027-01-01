import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import {
  brandKey,
  connectorFingerprint,
  validateConnectorDefinition,
} from '@compra-car/core/agents';

const quote = (s: string) => "'" + s.replaceAll("'", "''") + "'";
const json = (v: unknown) => quote(JSON.stringify(v)) + '::jsonb';
/** Declared domain fixture. The child uses real normalization, ledger, admission, claim and source adapters. */
export async function seedM44Runtime(
  sql: (q: string) => Promise<string>,
  options: { native?: boolean; initialCas?: boolean } = {},
) {
  const baseline = JSON.parse(
    await readFile(
      new URL('../../docs/agents/receipts/planner-v2-m2-compatible-qa.json', import.meta.url),
      'utf8',
    ),
  );
  const raw = baseline.snapshot;
  for (const key of [
    'models',
    'mmvs',
    'years',
    'products',
    'fipe',
    'prices',
    'spec',
    'opportunities',
    'jobs',
    'reservations',
    'v1Products',
    'v1Models',
    'v1Mmvs',
    'controls',
  ])
    raw[key] = [];
  raw.brands = ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN'];
  const initialAuthority = options.initialCas ? 'V1' : 'V2';
  const initialEpoch = options.initialCas ? 1 : 2;
  const headers = `select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"${initialAuthority}","x-bootsy-epoch":"${initialEpoch}"}',true);`;
  const statements: string[] = [];
  for (const brand of raw.brands as string[]) {
    if (options.native && brand === 'BAIC') continue;
    const id = randomUUID(),
      target = randomUUID(),
      connector = randomUUID();
    const definition = validateConnectorDefinition({
      brand,
      market: 'BR',
      allowedDomains: ['manufacturer.example.com'],
      sourceEntries: [
        {
          type: 'MODEL_PAGE',
          url: 'https://manufacturer.example.com/m44-' + brand.toLowerCase(),
          priority: 1,
        },
      ],
      searchHints: [],
      terminologyHints: [],
    });
    statements.push(`insert into public.catalog_models(id,brand,market,model,status) values('${id}',${quote(brand)},'BR','M44 Runtime ${brand}','ACTIVE');
      insert into public.brand_connector_targets(id,brand,brand_key,market,enabled,origin) values('${target}',${quote(brand)},${quote(brandKey(brand))},'BR',true,'MANUAL');
      insert into public.brand_connectors(id,target_id,version,status,fingerprint,allowed_domains,source_entries,search_hints,terminology_hints)
       values('${connector}','${target}',1,'ACTIVE',${quote(connectorFingerprint(definition))},array['manufacturer.example.com'],${json(definition.sourceEntries)},array[]::text[],array[]::text[]);`);
  }
  const schedules = Object.fromEntries(
    [
      'WATCHER',
      'BRAND_CONNECTOR',
      'MMV_DISCOVERY',
      'FIPE_DISCOVERY',
      'PRODUCT_YEAR',
      'PRICE_INTELLIGENCE',
      'SPEC_INTELLIGENCE',
    ].map((agent) => [agent, { autoRun: agent !== 'WATCHER', frequency: 4, hour: 0 }]),
  );
  await sql(`begin;${headers}
    update bootsy_authority.control set authority='${initialAuthority}',epoch=${initialEpoch},revision=${initialEpoch};
    update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentSchedules}',${json(schedules)}),
      actor_id=(select id from public.profiles where role='admin' and status='active' limit 1);
    ${options.native ? `update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentControls}',${json(raw.policy.agents)});` : ''}
    ${statements.join('\n')}
    alter table public.agent_source_snapshots alter column observed_at set default clock_timestamp();
    alter table public.qa_runtime_worker_capabilities alter column last_seen_at set default now();
    grant usage on schema public to service_role,authenticated,anon;
    create role m44_authenticator login noinherit password 'm44_disposable_only';
    grant service_role,authenticated,anon to m44_authenticator;
    commit;`);
  await sql(
    await readFile(
      new URL('./test/fixtures/planner-v2-m42a4-observed-acl.sql', import.meta.url),
      'utf8',
    ),
  );
  // Replace only the structural test snapshot. This is NOT a deployable migration.
  await sql(`create or replace function public.m42a3_previous_snapshot() returns jsonb
    language sql stable security definer set search_path='' as $f$
    with p as(select * from public.qa_execution_policy_revisions order by version desc limit 1),
    models as(select id,brand,market,model from public.catalog_models where model like 'M44 Runtime %'),
    workers as(select jsonb_build_object('live',last_seen_at>statement_timestamp()-interval '2 minutes','commit',commit_sha,'capabilities',capabilities) w from public.qa_runtime_worker_capabilities where disabled_at is null)
    select jsonb_build_object('snapshot',${json(raw)}||jsonb_build_object('capturedAt',statement_timestamp(),
      'policy',${json(raw.policy)}||jsonb_build_object('hash',md5(row_to_json(p)::text)),
      'models',coalesce((select jsonb_agg(to_jsonb(m) order by id) from models m),'[]')),
     'context',jsonb_build_object('version','PLANNER_V2_M2_CONTEXT_V1','projectId','shfsjyjxmgwnlexmdkcs',
      'capturedAt',statement_timestamp(),'policyVersion',p.version,'reviews','[]'::jsonb,'attempts','[]'::jsonb,'priceOutcomes','[]'::jsonb,
      'workers',coalesce((select jsonb_agg(w) from workers),'[]'),
      'schedules',(select jsonb_agg(jsonb_build_object('brand',brand,'agent',agent,'is_open',true,'next_at',null,'policy_reason','ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'))
       from jsonb_array_elements_text(${json(raw.brands)}) b(brand) cross join unnest(array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE'])a(agent)),
      'sources',(select jsonb_agg(jsonb_build_object('brand',brand,'agent',agent,'configured',true,'authority','ISOLATED_REGISTERED_SOURCE_FIXTURE','snapshot_count',0))
       from jsonb_array_elements_text(${json(raw.brands)}) b(brand) cross join unnest(array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE'])a(agent))),
     'm41',jsonb_build_object('version','PLANNER_V2_M43_READ_V1','authority',to_jsonb(c),'certificates','[]'::jsonb,'researchAttempts','[]'::jsonb),
     'm42a1',jsonb_build_object('version','PLANNER_V2_M42A1_READ_V1','executionEvidence','[]'::jsonb,'contracts','{}'::jsonb),
     'm3',jsonb_build_object('version','PLANNER_V2_M3_READ_V1','capturedAt',statement_timestamp(),'authority',c.authority,'executionAuthorized',false,
       'frontier',coalesce((select jsonb_agg(jsonb_build_object('key',entity_key,'revision',revision,'factsVersion',facts_version)) from bootsy_planner_v2.entity_clock),'[]'),
       'history','[]'::jsonb)) from p cross join bootsy_authority.control c where c.singleton
    $f$;`);
  const initialTransitions = options.initialCas
    ? JSON.parse(
        await sql(
          "select jsonb_build_array(bootsy_authority.cas('V1',1,1,'DRAINING','isolated initial binary release drain'));",
        ),
      )
    : [];
  if (options.initialCas)
    initialTransitions.push(
      JSON.parse(
        await sql(
          "select bootsy_authority.cas('DRAINING',2,2,'V2','isolated initial binary release activation')",
        ),
      ),
    );
  return {
    initialTransitions,
    brands: raw.brands as string[],
    expectedJobs: 10,
    fixtures: [
      'five MM without MY/product',
      'registered documentation-domain entries; external transport denied',
      'controlled schedule read',
      'structural bounded snapshot with live SQL facts and frontiers',
    ],
  };
}
