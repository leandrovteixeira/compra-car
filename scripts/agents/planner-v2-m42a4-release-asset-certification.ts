import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

export async function certifyM44ReleaseAsset(
  sql: (q: string) => Promise<string>,
  docker: (args: string[], input?: string) => Promise<string>,
  postgres: string,
) {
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
  const asset = await readFile(
    new URL('../../ops/planner-v2/M42B_APPROVAL_REQUIRED_guard.sql', import.meta.url),
    'utf8',
  );
  const guardHash = () =>
    sql("select md5(pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure))");
  const financial = () =>
    sql(
      "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by id),'')) from public.agent_spend_reservations r",
    );
  const before = await financial();
  const execute = (action: string, epoch: number, hash: string, role = '') =>
    docker(
      [
        'exec',
        '-i',
        postgres,
        'psql',
        '-U',
        'postgres',
        '-X',
        '-qAt',
        '-v',
        'ON_ERROR_STOP=1',
        '-v',
        'approval_reference=ISOLATED_ASSET_CERTIFICATION_ONLY',
        '-v',
        'guard_action=' + action,
        '-v',
        'expected_epoch=' + epoch,
        '-v',
        'expected_revision=' + epoch,
        '-v',
        'expected_guard_hash=' + hash,
      ],
      role + asset,
    );
  await sql("update bootsy_authority.control set authority='DRAINING',epoch=2,revision=2");
  const original = await guardHash();
  await assert.rejects(
    execute('OPEN', 2, original, 'set role service_role;'),
    /permission denied|ADMINISTRATIVE_APPROVAL_REQUIRED/u,
  );
  await assert.rejects(execute('OPEN', 2, '0'.repeat(32)), /OPERATIONAL_GUARD_DRIFT/u);
  assert.equal(await guardHash(), original);
  const opened = JSON.parse((await execute('OPEN', 2, original)).split('\n').at(-1)!);
  assert.equal(opened.authority.authority, 'DRAINING');
  assert.equal(opened.authority.epoch, 2);
  await sql(
    "select bootsy_authority.cas('DRAINING',2,2,'V2','isolated prepared guard certification')",
  );
  assert.equal(
    await sql(
      `begin;set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"3"}';select bootsy_planner_v2.assert_operational();rollback;`,
    ),
    '3',
  );
  await assert.rejects(
    sql(
      `begin;set local request.headers='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}';select bootsy_planner_v2.assert_operational();rollback;`,
    ),
    /V2_STALE_PRODUCER/u,
  );
  await assert.rejects(execute('CLOSE', 3, await guardHash()), /EXPECTED_DRAIN_FRAME_REQUIRED/u);
  await sql("select bootsy_authority.cas('V2',3,3,'DRAINING','isolated prepared guard rollback')");
  const closed = JSON.parse((await execute('CLOSE', 4, await guardHash())).split('\n').at(-1)!);
  await sql(
    "select bootsy_authority.cas('DRAINING',4,4,'V1','isolated prepared guard return to V1')",
  );
  await assert.rejects(
    sql('select bootsy_planner_v2.assert_operational()'),
    /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
  );
  assert.equal(await financial(), before);
  return {
    version: 'M44_APPROVAL_ASSET_CERTIFICATION_V1',
    isolated: true,
    qaConnections: 0,
    providerCalls: 0,
    opened,
    closed,
    staleEpochRejected: true,
    driftRejected: true,
    serviceRoleRejected: true,
    activeAuthorityMutationRejected: true,
    financialHistoryUnchanged: true,
    actualQaExecution: 'NOT_RUN_REQUIRES_M42B_APPROVAL',
  };
}
