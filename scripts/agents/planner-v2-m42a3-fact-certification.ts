import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';

const quote = (s: string) => "'" + s.replaceAll("'", "''") + "'";

/** Real SQL bodies and observed role ACLs, only in the disposable caller-owned database. */
export async function certifyFactBoundaries(sql: (query: string) => Promise<string>) {
  const file = (path: string) => readFile(new URL(path, import.meta.url), 'utf8');
  await sql(await file('./test/fixtures/planner-v2-m42a3-watcher-types.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-watcher-validators.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-fact-schema.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-controlled-agent.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-fact-originals.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-canonical-originals.sql'));
  await sql(await file('./test/fixtures/planner-v2-m42a3-fact-acl.sql'));
  await sql(`create or replace function bootsy_planner_v2.assert_operational() returns bigint
    language plpgsql security definer set search_path='' as $f$
    begin raise exception 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN' using errcode='55000';end $f$;`);
  await sql(
    'begin;' +
      (await file(
        '../../supabase/migrations/20270101013238_qa_planner_v2_m42a3_fact_boundaries.sql',
      )) +
      'commit;',
  );
  const actor = randomUUID();
  await sql(`insert into public.profiles(id,role,status) values('${actor}','admin','active');
    grant execute on function public.qa_register_incremental_identity(jsonb,uuid,uuid) to service_role;
    revoke all on function public.qa_register_incremental_identity(jsonb,uuid,uuid) from public,anon,authenticated;
    update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentSchedules}',
      '{"WATCHER":{"autoRun":false,"frequency":4,"hour":0}}'),paused=false,mode='SUPERVISED';
    insert into public.watcher_sources(id,feed_url,definition,settings,config_version) values('motor1-br-pilot',
      'https://motor1.uol.com.br/rss/',
      '{"id":"motor1-br-pilot","feedUrl":"https://motor1.uol.com.br/rss/","editorialMarket":"BR","language":"pt-BR","sourceRank":1,"enabled":true}',
      '{"requestUrl":"https://motor1.uol.com.br/rss/","allowedHosts":["motor1.uol.com.br"],"allowedArticleHosts":["motor1.uol.com.br"],"allowRelativeUrls":false,"pollIntervalSeconds":3600}',1);
    insert into public.watcher_source_state(source_id,state_version,consecutive_failures) values('motor1-br-pilot',1,0);`);
  const api = (
    authority: string,
    epoch: number,
    path: string,
    expression: string,
    role = 'service_role',
  ) =>
    `begin;set local role ${role};select set_config('request.headers',${quote(
      JSON.stringify({
        'x-bootsy-protocol': 'PLANNER_AUTHORITY_V1',
        'x-bootsy-authority': authority,
        'x-bootsy-epoch': String(epoch),
      }),
    )},true);set local request.method='POST';select set_config('request.path',${quote('/rpc/' + path)},true);
    select public.qa_planner_api_pre_request();select ${expression};commit;`;
  const tests: string[] = [];
  const financialBaseline = await sql(
    "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by r.id),'')) from public.agent_spend_reservations r",
  );
  const bindingsBaseline = await sql('select count(*) from bootsy_planner_v2.job_bindings');
  for (const [authority, epoch] of [
    ['V1', 1],
    ['DRAINING', 2],
    ['V2', 3],
    ['DRAINING', 4],
    ['V1', 5],
  ] as const) {
    // Isolated authority fixture only. No claim that this is the release-management CAS binary.
    await sql(
      `update bootsy_authority.control set authority='${authority}',epoch=${epoch},revision=${epoch};`,
    );
    for (const brand of ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN']) {
      const command = randomUUID();
      const request = `public.qa_register_incremental_identity('{"brand":"${brand}","model":"Fixture Canonical ${epoch}"}', '${actor}','${command}')`;
      const result = JSON.parse(
        (await sql(api(authority, epoch, 'qa_register_incremental_identity', request)))
          .split('\n')
          .at(-1)!,
      );
      assert.equal(result.identityLevel, 'MM');
      assert.equal(result.mmvId, null);
      const replay = JSON.parse(
        (await sql(api(authority, epoch, 'qa_register_incremental_identity', request)))
          .split('\n')
          .at(-1)!,
      );
      assert.equal(replay.replayed, true);
      assert.equal(replay.modelId, result.modelId);
      assert.ok(
        Number(
          await sql(
            `select count(*) from bootsy_planner_v2.outbox where source_table='catalog_models' and source_key like '%${result.modelId}%'`,
          ),
        ) > 0,
      );
    }
    await assert.rejects(
      sql(api(authority, epoch, 'qa_planner_v2_next_ready', 'public.qa_planner_v2_next_ready()')),
      authority === 'DRAINING'
        ? /PLANNER_V2_DISPATCH_FORBIDDEN/u
        : /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
    );
    tests.push(
      `${authority}/${epoch}: authorized canonical fact, physically closed operational gate`,
    );
    {
      const lease = JSON.parse(
        (
          await sql(
            api(
              authority,
              epoch,
              'watcher_claim_source',
              "public.watcher_claim_source('motor1-br-pilot','fixture-consumer',60)",
            ),
          )
        )
          .split('\n')
          .at(-1)!,
      );
      assert.equal(lease.source_id, 'motor1-br-pilot');
      const released = (
        await sql(
          api(
            authority,
            epoch,
            'watcher_release_source',
            `public.watcher_release_source('motor1-br-pilot','${lease.token}',null)`,
          ),
        )
      )
        .split('\n')
        .at(-1)!;
      assert.equal(released, 't');
      tests.push(
        'service_role source claim and release with observed ACL plus minimal column grants',
      );
    }
  }
  assert.equal(
    await sql(
      "select md5(coalesce(string_agg(to_jsonb(r)::text,'' order by r.id),'')) from public.agent_spend_reservations r",
    ),
    financialBaseline,
  );
  assert.equal(await sql('select count(*) from bootsy_planner_v2.job_bindings'), bindingsBaseline);
  return {
    version: 'M42A3_FACT_BOUNDARIES_V1',
    isolated: true,
    tests,
    passed: tests.length,
    qaConnections: 0,
    providerCalls: 0,
    transitionFixture: true,
    limitation: 'Does not certify five service binaries or the release-management CAS.',
  };
}
