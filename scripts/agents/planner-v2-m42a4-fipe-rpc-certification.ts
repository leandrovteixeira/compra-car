import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44FipeRpc(sql: (q: string) => Promise<string>) {
  if (
    (await sql("select to_regprocedure('public.qa_s28b_can_start_fipe(uuid)') is null")) === 't'
  ) {
    const capture = JSON.parse(
      await readFile(
        new URL('./test/fixtures/planner-v2-m42a4-fipe-failure-roots.json', import.meta.url),
        'utf8',
      ),
    );
    const source = capture.functions.find(
      (f: { name: string }) => f.name === 'qa_s28b_can_start_fipe',
    );
    assert.ok(source, 'FIPE_AUTHORIZATION_SOURCE_MISSING');
    await sql('set check_function_bodies=off;' + source.definition);
  }
  const before = await sql(
    "select jsonb_build_array(pg_get_functiondef('public.qa_s28b_can_start_fipe(uuid)'::regprocedure),pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure))",
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20270101204058_qa_planner_v2_m42a4_fipe_rpc_transaction.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const after = await sql(
    "select jsonb_build_array(pg_get_functiondef('public.qa_s28b_can_start_fipe(uuid)'::regprocedure),pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure))",
  );
  assert.equal(after, before, 'FIPE_PREDICATE_OR_QA_GUARD_CHANGED');
  await sql(`begin;set local transaction read only;
   set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';
   select bootsy_planner_v2.validated_operational_epoch();rollback;`);
  await assert.rejects(
    sql(`begin;set local transaction read only;
   set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"999"}';
   select bootsy_planner_v2.validated_operational_epoch();rollback;`),
    /V2_STALE_PRODUCER/u,
  );
  assert.equal(
    await sql(
      "select has_function_privilege('service_role','bootsy_planner_v2.validated_operational_epoch()','EXECUTE')",
    ),
    'f',
  );
  return {
    version: 'M44_READONLY_EXECUTION_TOKEN_SQL_V1',
    qaGuardUnchanged: true,
    staleReadOnlyTokenRejected: true,
    authorizationPredicateUnchanged: true,
    qaConnections: 0,
    providerCalls: 0,
    limitation: 'DDL assertion; positive PostgREST/Worker execution is certified separately.',
  };
}
