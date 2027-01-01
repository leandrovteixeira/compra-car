import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';

const quote = (s: string) => "'" + s.replaceAll("'", "''") + "'";
const hash = (s: string) => createHash('sha256').update(s).digest('hex');

/** Installs the candidate only in the caller's disposable PostgreSQL instance. */
export async function certifyMetadataEpochs(
  sql: (query: string) => Promise<string>,
  boot: string,
  commit: string,
) {
  const file = (name: string) =>
    readFile(new URL('../../supabase/migrations/' + name, import.meta.url), 'utf8');
  // Snapshot payload is a structural fixture here; this suite certifies metadata transport, not domain read completeness.
  await sql(`create function public.qa_planner_v2_m3_snapshot() returns jsonb language sql stable as $f$
    select jsonb_build_object('m3',jsonb_build_object('capturedAt',statement_timestamp()),
     'm41',jsonb_build_object('version','PLANNER_V2_M41_READ_V1','authority',jsonb_build_object(
      'authority',authority,'epoch',epoch,'revision',revision))) from bootsy_authority.control where singleton$f$;`);
  await sql(
    'begin;' + (await file('20261231224307_qa_planner_v2_m42a1_continuous_shadow.sql')) + 'commit;',
  );
  await sql(
    'begin;' + (await file('20270101005801_qa_planner_v2_m42a3_integration.sql')) + 'commit;',
  );
  const priorGuard = await sql(
    "select pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure)",
  );
  await sql(`create or replace function bootsy_planner_v2.assert_operational() returns bigint
    language plpgsql security definer set search_path='' as $f$
    begin raise exception 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN' using errcode='55000';end $f$;`);
  const api = (authority: string, epoch: number, expression: string, path: string) =>
    `begin;set local role service_role;select set_config('request.headers',${quote(
      JSON.stringify({
        'x-bootsy-protocol': 'PLANNER_AUTHORITY_V1',
        'x-bootsy-authority': authority,
        'x-bootsy-epoch': String(epoch),
      }),
    )},true);set local request.method='POST';select set_config('request.path',${quote('/rpc/' + path)},true);
    select public.qa_planner_api_pre_request();select ${expression};commit;`;
  const call = async (expression: string, path: string) =>
    JSON.parse((await sql(api('V2', 2, expression, path))).split('\n').at(-1)!);
  const names: string[] = [];
  await assert.rejects(
    sql('select public.qa_planner_v2_next_ready()'),
    /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
  );
  await assert.rejects(
    sql(api('V2', 2, 'public.qa_planner_v2_next_ready()', 'qa_planner_v2_next_ready')),
    /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
  );
  names.push('new READY selector stays physically prohibited with the closed operational guard');
  await sql(
    api('V2', 2, 'public.qa_planner_v2_m3_snapshot()', 'qa_planner_v2_m3_snapshot').replace(
      'begin;',
      'begin read only;',
    ),
  );
  names.push('STABLE metadata POST works in a read-only transaction without a row lock');
  await assert.rejects(
    sql(
      api(
        'V1',
        1,
        "public.qa_planner_v2_shadow_acquire('" + boot + "','" + commit + "')",
        'qa_planner_v2_shadow_acquire',
      ),
    ),
    /SHADOW_AUTHORITY_STALE/u,
  );
  names.push('old producer rejected by the metadata API boundary');
  const c = await call(
    `public.qa_planner_v2_shadow_acquire('${boot}','${commit}')`,
    'qa_planner_v2_shadow_acquire',
  );
  assert.equal(c.phase, 'NEW');
  assert.equal(c.executionAuthorized, false);
  names.push('V2 metadata producer admitted through service_role without operational permission');
  const item = {
    key: '1:M43:CERT',
    kind: 'HISTORY',
    data: { reference: 'M43:CERT', satisfactionProof: false, goalKeys: [] },
  };
  const captured = c.snapshot.m3.capturedAt;
  const policyHash = await sql(
    'select md5(row_to_json(p)::text) from public.qa_execution_policy_revisions p order by version desc limit 1',
  );
  const metadata = {
    version: 'PLANNER_V2_M3_FRAME_V1',
    mode: 'SHADOW',
    authority: 'V2',
    epoch: 2,
    executionAuthorized: false,
    capturedAt: captured,
    policyVersion: 701,
    policyHash,
    count: 1,
    digest: hash(hash(plannerCanonicalJson(item))),
    frontier: [],
  };
  const step = (op: string, payload: unknown = {}) =>
    call(
      `public.qa_planner_v2_shadow_step('${c.id}','${c.token}',${quote(op)},${quote(JSON.stringify(payload))}::jsonb)`,
      'qa_planner_v2_shadow_step',
    );
  await step('BEGIN', metadata);
  await step('STAGE', { items: [item] });
  await step('STAGE', { items: [item] });
  assert.equal(
    await sql(`select count(*) from bootsy_planner_v2.ledger_stage where frame_id='${c.id}'`),
    '1',
  );
  names.push('staging replay is idempotent with one durable item');
  const secondBoot = '2027-01-01T00:00:00Z';
  await sql(`insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,capabilities,last_seen_at)
    values('${secondBoot}','${commit}','["RUNTIME_ADMISSION_V1"]',clock_timestamp());`);
  const busy = await call(
    `public.qa_planner_v2_shadow_acquire('${secondBoot}','${commit}')`,
    'qa_planner_v2_shadow_acquire',
  );
  assert.equal(busy.phase, 'BUSY');
  await sql(
    `update bootsy_planner_v2.shadow_cycle set lease_until=clock_timestamp()-interval '1 second' where singleton;`,
  );
  const resumed = await call(
    `public.qa_planner_v2_shadow_acquire('${secondBoot}','${commit}')`,
    'qa_planner_v2_shadow_acquire',
  );
  assert.equal(resumed.phase, 'STAGING');
  assert.equal(resumed.staged, 1);
  await assert.rejects(step('SEAL'), /SHADOW_EXACT_LEASE_REQUIRED/u);
  c.token = resumed.token;
  names.push(
    'a second Worker resumes the exact durable cursor after crash and fences the old lease',
  );
  await step('SEAL');
  await step('APPLY');
  const end = await step('CONSUME');
  assert.equal(end.phase, 'COMPLETE');
  assert.equal(end.executionAuthorized, false);
  names.push('V2 frame stages, seals, applies and consumes with explicit epoch');
  await sql(
    "begin;update bootsy_authority.control set authority='DRAINING',epoch=3,revision=3;commit;",
  );
  await assert.rejects(
    sql(
      api(
        'V2',
        2,
        `public.qa_planner_v2_shadow_step('${c.id}','${c.token}','CONSUME','{}')`,
        'qa_planner_v2_shadow_step',
      ),
    ),
    /SHADOW_AUTHORITY_STALE/u,
  );
  names.push('DRAINING fences stale metadata workers');
  await sql("begin;update bootsy_authority.control set authority='V1',epoch=4,revision=4;commit;");
  const rollback = await sql(
    api(
      'V1',
      4,
      `public.qa_planner_v2_shadow_acquire('${boot}','${commit}')`,
      'qa_planner_v2_shadow_acquire',
    ),
  );
  assert.equal(JSON.parse(rollback.split('\n').at(-1)!).phase, 'NEW');
  await assert.rejects(
    sql(
      api(
        'V1',
        1,
        `public.qa_planner_v2_shadow_acquire('${boot}','${commit}')`,
        'qa_planner_v2_shadow_acquire',
      ),
    ),
    /SHADOW_AUTHORITY_STALE/u,
  );
  names.push('rollback epoch starts a new frame and never revives V1/1');
  // Return this disposable instance to the existing regression fixture's state.
  await sql("update bootsy_authority.control set authority='V2',epoch=2,revision=2;");
  await sql(priorGuard);
  return {
    version: 'M42A3_METADATA_EPOCH_V1',
    isolated: true,
    snapshotFixture: true,
    tests: names,
    passed: names.length,
    operationalQaConnections: 0,
    providerCalls: 0,
    limitation: 'No domain snapshot or five-service binary certification implied.',
  };
}
