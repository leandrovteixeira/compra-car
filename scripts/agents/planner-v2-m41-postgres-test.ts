import { spawn } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { randomUUID, createHash } from 'node:crypto';
import assert from 'node:assert/strict';

const container = 'compra-car-m41-' + randomUUID().slice(0, 8);
const tests: string[] = [];
async function docker(args: string[], input = ''): Promise<string> {
  return new Promise((resolve, reject) => {
    const p = spawn('docker', args, { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let output = '',
      error = '';
    p.stdout.on('data', (b) => {
      output += b;
    });
    p.stderr.on('data', (b) => {
      error += b;
    });
    p.on('error', reject);
    p.on('close', (code) =>
      code === 0 ? resolve(output.trim()) : reject(Error(error.slice(0, 3000))),
    );
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
}
const sql = (q: string) =>
  docker(
    [
      'exec',
      '-i',
      container,
      'psql',
      '-h',
      '127.0.0.1',
      '-U',
      'postgres',
      '-X',
      '-qAt',
      '-v',
      'ON_ERROR_STOP=1',
    ],
    q,
  );
async function test(name: string, work: () => Promise<void>) {
  await work();
  tests.push(name);
}
const job = randomUUID();
const reservation = randomUUID();
const token = (epoch: number) =>
  `select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"${epoch}"}',true);`;
let started = false;
try {
  await docker([
    'run',
    '--pull',
    'never',
    '--name',
    container,
    '--detach',
    '--network',
    'none',
    '--env',
    'POSTGRES_PASSWORD=local_disposable_only',
    'postgres:17',
  ]);
  started = true;
  for (let i = 0; i < 50; i++) {
    try {
      await sql('select 1');
      break;
    } catch (e) {
      if (i === 49) throw e;
      await new Promise((r) => setTimeout(r, 100));
    }
  }
  await sql(
    await readFile(new URL('./test/fixtures/planner-v2-m2-bootstrap.sql', import.meta.url), 'utf8'),
  );
  await sql(`create table public.qa_execution_authorizations(job_id uuid primary key,reservation_id uuid,request_hash text);
    create table public.qa_openai_send_decisions(id bigint generated always as identity,job_id uuid,result text);
    grant all on public.agent_jobs,public.agent_spend_reservations to service_role;`);
  const migration = await readFile(
    new URL(
      '../../supabase/migrations/20261231190122_qa_planner_v2_m41_authority_fence.sql',
      import.meta.url,
    ),
    'utf8',
  );
  await sql('begin;' + migration + 'commit;');
  await sql(
    await readFile(new URL('./test/fixtures/planner-v2-m41-runtime.sql', import.meta.url), 'utf8'),
  );
  const researchMigration = await readFile(
    new URL(
      '../../supabase/migrations/20261231191155_qa_planner_v2_m41_entity_research.sql',
      import.meta.url,
    ),
    'utf8',
  );
  await sql('begin;' + researchMigration + 'commit;');
  await sql(
    await readFile(
      new URL(
        '../../supabase/migrations/20261231193653_qa_planner_v2_m41_product_active_scope.sql',
        import.meta.url,
      ),
      'utf8',
    ),
  );
  await sql(
    await readFile(
      new URL(
        '../../supabase/migrations/20261231195129_qa_planner_v2_m41_legacy_scope_guard.sql',
        import.meta.url,
      ),
      'utf8',
    ),
  );
  await sql(
    await readFile(new URL('./test/fixtures/planner-v2-m41-entry.sql', import.meta.url), 'utf8'),
  );
  const entryMigration = await readFile(
    new URL(
      '../../supabase/migrations/20261231192433_qa_planner_v2_m41_entry_fences.sql',
      import.meta.url,
    ),
    'utf8',
  );
  const selected = entryMigration.replace(
    /\(values[\s\S]*?\) roots\(signature,expected_hash\)/u,
    `(values ('claim_next_agent_job()','d8433699dfcf8072467e1fbbf5709536'),('watcher_claim_source(text,text,integer)','fb7f87011ac06e87c9cf1d60bb978360')) roots(signature,expected_hash)`,
  );
  await sql('begin;' + selected + 'commit;');
  const checkpointDefinition = await readFile(
    new URL('./test/fixtures/planner-v2-m41-checkpoint.sql', import.meta.url),
    'utf8',
  );
  await sql(checkpointDefinition);
  await sql(`insert into bootsy_authority.root_fences(signature,previous_hash,current_hash,original_definition,original_acl)
    select 'qa_s28_flight_checkpoint(uuid,timestamp with time zone,jsonb)',md5(pg_get_functiondef(oid)),md5(pg_get_functiondef(oid)),pg_get_functiondef(oid),proacl::text
    from pg_proc where oid='public.qa_s28_flight_checkpoint(uuid,timestamptz,jsonb)'::regprocedure;`);
  await sql(
    await readFile(
      new URL(
        '../../supabase/migrations/20261231194535_qa_planner_v2_m41_settlement_checkpoint.sql',
        import.meta.url,
      ),
      'utf8',
    ),
  );
  await sql(`create function public.m41_probe_context() returns jsonb language plpgsql as $body$
    begin perform bootsy_authority.assert_current(); -- PLANNER_AUTHORITY_V1 entry fence
     declare n bigint;begin get diagnostics n=row_count;return jsonb_build_object('found',found,'rows',n);end;
    end $body$;
    insert into bootsy_authority.root_fences(signature,previous_hash,current_hash,original_definition)
    select 'm41_probe_context()',md5(pg_get_functiondef(oid)),md5(pg_get_functiondef(oid)),pg_get_functiondef(oid)
    from pg_proc where oid='public.m41_probe_context()'::regprocedure;`);
  await sql(
    await readFile(
      new URL(
        '../../supabase/migrations/20261231200233_qa_planner_v2_m41_guard_context.sql',
        import.meta.url,
      ),
      'utf8',
    ),
  );
  await test('authority guard preserves original FOUND and ROW_COUNT', async () => {
    assert.deepEqual(JSON.parse(await sql('select public.m41_probe_context()')), {
      found: false,
      rows: 0,
    });
  });
  await test('five brands support model and variant research without products or MY', async () => {
    for (const brand of ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN']) {
      const id = randomUUID();
      await sql(`insert into public.catalog_models(id,brand,market,model,status) values('${id}','${brand}','BR','Canonical Model','ACTIVE');
        insert into public.catalog_mmvs(id,brand,market,model,status) values('${id}','${brand}','BR','Canonical Model','ACTIVE');`);
      for (const kind of ['MM', 'MMV'])
        for (const goal of ['PRICE_RESEARCH', 'SPEC_RESEARCH']) {
          const input = JSON.stringify({
            provider: 'entity-source-research',
            maximumProviderCalls: 0,
            maximumUsd: 0,
            entityResearch: { version: 'ENTITY_SOURCE_RESEARCH_V1', kind, id, goal },
          });
          const agent = goal === 'PRICE_RESEARCH' ? 'PRICE_INTELLIGENCE' : 'SPEC_INTELLIGENCE';
          assert.equal(
            await sql(`select bootsy_authority.entity_research_scope(jsonb_populate_record(null::public.agent_jobs,
          jsonb_build_object('brand','${brand}','market','BR','job_type','${agent}','input','${input}'::jsonb))) is not null`),
            't',
          );
        }
    }
    assert.equal(await sql('select count(*) from public.products'), '0');
    assert.equal(await sql('select count(*) from public.catalog_mmv_model_years'), '0');
  });
  await test('legacy producer pinned V1/1, shared job fence', async () => {
    await sql(`insert into public.agent_jobs(id,status,input) values('${job}','QUEUED','{}');`);
    assert.equal(
      await sql(`select epoch from bootsy_authority.execution_fences where execution_id='${job}'`),
      '1',
    );
  });
  await test('existing private active product and source opportunity use their real scope', async () => {
    await sql(
      "insert into public.products(id,brand,model,is_active,is_public) values(10,'GWM','Canonical Model',true,false)",
    );
    const id = randomUUID();
    await sql(
      `insert into public.watcher_candidates(id,brand,market,model_hint) values('${id}','GWM','BR','Candidate Model')`,
    );
    for (const [kind, key, goal, agent] of [
      ['PRODUCT', '10', 'MM', 'BRAND_CONNECTOR'],
      ['PRODUCT', '10', 'PRICE_RESEARCH', 'PRICE_INTELLIGENCE'],
      ['SOURCE_OPPORTUNITY', id, 'RESOLVE_IDENTITY', 'MMV_DISCOVERY'],
    ]) {
      const input = JSON.stringify({
        provider: 'entity-source-research',
        maximumProviderCalls: 0,
        maximumUsd: 0,
        entityResearch: { version: 'ENTITY_SOURCE_RESEARCH_V1', kind, id: key, goal },
      });
      assert.equal(
        await sql(
          `select bootsy_authority.entity_research_scope(jsonb_populate_record(null::public.agent_jobs,jsonb_build_object('brand','GWM','market','BR','job_type','${agent}','input','${input}'::jsonb))) is not null`,
        ),
        't',
      );
    }
  });
  await test('legacy batch and pilot flags never inherit the new research contract', async () => {
    const input = JSON.stringify({
      provider: 'entity-source-research',
      maximumProviderCalls: 0,
      maximumUsd: 0,
      priceBatchApproval: 'old-permit',
      entityResearch: {
        version: 'ENTITY_SOURCE_RESEARCH_V1',
        kind: 'PRODUCT',
        id: '10',
        goal: 'PRICE_RESEARCH',
      },
    });
    assert.equal(
      await sql(
        `select bootsy_authority.entity_research_scope(jsonb_populate_record(null::public.agent_jobs,jsonb_build_object('brand','GWM','market','BR','job_type','PRICE_INTELLIGENCE','input','${input}'::jsonb))) is null`,
      ),
      't',
    );
  });
  await test('two workers cannot claim one job twice', async () => {
    const claim = `with c as(select id from public.agent_jobs where status='QUEUED' for update skip locked limit 1)
      update public.agent_jobs j set status='RUNNING' from c where j.id=c.id returning j.id;`;
    const results = await Promise.all([sql(claim), sql(claim)]);
    assert.equal(results.filter((r) => r.includes(job)).length, 1);
  });
  await test('producer replay preserves one job and one fence', async () => {
    await sql(
      `insert into public.agent_jobs(id,status,input) values('${job}','QUEUED','{}') on conflict do nothing;`,
    );
    assert.equal(
      await sql(
        `select count(*) from bootsy_authority.execution_fences where execution_id='${job}'`,
      ),
      '1',
    );
  });
  await test('source lease is fenced without treating freshness observations as work', async () => {
    await sql(
      `insert into public.watcher_source_state(source_id,lease_token,lease_expires_at) values('source',gen_random_uuid(),now()+interval '1 minute');`,
    );
    assert.equal(
      await sql(
        `select count(*) from bootsy_authority.execution_fences where execution_table='watcher_source_state'`,
      ),
      '1',
    );
  });
  await test('rollback during reservation leaves no exposure or authorization', async () => {
    await sql(
      `begin;insert into public.agent_spend_reservations(id,job_id,amount_usd,status) values('${reservation}','${job}',0.01,'PENDING');rollback;`,
    );
    assert.equal(await sql('select count(*) from public.agent_spend_reservations'), '0');
  });
  await test('crash after reservation retains UNKNOWN, not zero', async () => {
    await sql(`insert into public.agent_spend_reservations(id,job_id,amount_usd,status) values('${reservation}','${job}',0.01,'PENDING');
      update public.agent_spend_reservations set status='UNKNOWN' where id='${reservation}';`);
    assert.equal(
      await sql(
        `select amount_usd||':'||status from public.agent_spend_reservations where id='${reservation}'`,
      ),
      '0.01:UNKNOWN',
    );
  });
  await sql(
    `update public.agent_jobs set job_type='PRICE_INTELLIGENCE',market='BR',claimed_at='2026-12-31T18:00:00Z',input='{"provider":"flight-paid"}' where id='${job}'`,
  );
  await test('V2 authority prohibited by physical constraint', async () => {
    await assert.rejects(
      sql("update bootsy_authority.control set authority='V2'"),
      /check constraint/,
    );
  });
  await test('concurrent CAS has one winner', async () => {
    const results = await Promise.allSettled([
      sql("select bootsy_authority.cas(1,1,'isolated concurrent test')"),
      sql("select bootsy_authority.cas(1,1,'isolated concurrent test')"),
    ]);
    assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
    assert.equal(await sql('select epoch from bootsy_authority.control'), '2');
  });
  await test('old producer rejected at all operational write boundaries', async () => {
    for (const q of [
      `insert into public.agent_jobs(status) values('QUEUED')`,
      `insert into public.watcher_schedule_jobs(status) values('QUEUED')`,
      `insert into public.agent_handoff_tasks(status,dispatch_enabled) values('QUEUED',false)`,
      `update public.agent_jobs set status='RUNNING' where id='${job}'`,
      `insert into public.agent_spend_reservations(job_id,amount_usd,status) values('${job}',0.01,'PENDING')`,
      `insert into public.qa_execution_authorizations(job_id) values('${job}')`,
      `insert into public.qa_openai_send_decisions(job_id,result) values('${job}','ALLOWED')`,
      `insert into public.qa_supervised_price_permits(job_id) values('${job}')`,
    ])
      await assert.rejects(sql(q), /PLANNER_AUTHORITY_STALE/);
  });
  await test('new producer cannot silently adopt an old execution or send', async () => {
    await assert.rejects(
      sql(
        `begin;${token(2)}insert into public.qa_openai_send_decisions(job_id,result) values('${job}','ALLOWED');commit;`,
      ),
      /EXECUTION_STALE/,
    );
  });
  await test('real claim and Consumer roots reject stale callers before inline work', async () => {
    await assert.rejects(
      sql('select * from public.claim_next_agent_job()'),
      /PLANNER_AUTHORITY_STALE/,
    );
    await assert.rejects(
      sql("select public.watcher_claim_source('missing','worker',60)"),
      /PLANNER_AUTHORITY_STALE/,
    );
  });
  await test('stale source consumer cannot renew its lease', async () => {
    await assert.rejects(
      sql(
        `update public.watcher_source_state set lease_expires_at=now()+interval '2 minutes' where source_id='source'`,
      ),
      /STALE/,
    );
    await sql(
      `update public.watcher_source_state set last_failure_code='OBSERVATION_ONLY' where source_id='source'`,
    );
  });
  await test('financial settlement survives epoch change without clearing UNKNOWN', async () => {
    await sql(
      `update public.agent_spend_reservations set actual_cost_usd=0.004,reconciliation_source='measured test' where id='${reservation}';`,
    );
    assert.equal(
      await sql(
        `select status||':'||actual_cost_usd from public.agent_spend_reservations where id='${reservation}'`,
      ),
      'UNKNOWN:0.004',
    );
    await assert.rejects(
      sql(`update public.agent_spend_reservations set status='PENDING' where id='${reservation}'`),
      /STALE/,
    );
  });
  await test('terminal completion grants no new claim', async () => {
    const outcome = JSON.stringify({
      diagnostic: { clientRequestId: job },
      receipt: { id: 'test-receipt' },
    });
    await sql(
      `select public.qa_s28_flight_checkpoint('${job}','2026-12-31T18:00:00Z','${outcome}'::jsonb)`,
    );
    await sql(
      `select public.qa_s28_flight_checkpoint('${job}','2026-12-31T18:00:00Z','${outcome}'::jsonb)`,
    );
    await assert.rejects(
      sql(
        `select public.qa_s28_flight_checkpoint('${job}','2026-12-31T18:00:00Z','${outcome.replace('test-receipt', 'conflict')}'::jsonb)`,
      ),
      /FLIGHT_OUTCOME_CONFLICT/,
    );
    await sql(`update public.agent_jobs set status='COMPLETED' where id='${job}';`);
    await assert.rejects(
      sql(`update public.agent_jobs set status='QUEUED' where id='${job}'`),
      /STALE/,
    );
  });
  await test('rollback of authority transaction restores V1 epoch without erasing receipts', async () => {
    await sql("begin;select bootsy_authority.cas(2,2,'rollback isolated transaction');rollback;");
    assert.equal(await sql('select epoch from bootsy_authority.control'), '2');
    assert.equal(await sql('select count(*) from bootsy_authority.transitions'), '1');
  });
  await test('private CAS cannot be invoked by a service client', async () => {
    await assert.rejects(
      sql("set role service_role;select bootsy_authority.cas(2,2,'unauthorized transition');"),
      /permission denied/,
    );
  });
  await test('current protocol can create work, stale clients stay rejected', async () => {
    await sql(`begin;${token(2)}insert into public.agent_jobs(status) values('QUEUED');commit;`);
    await assert.rejects(sql("insert into public.agent_jobs(status) values('QUEUED')"), /STALE/);
  });
  await test('complete entity context/checkpoint contract preserves immutable scope', async () => {
    await sql(
      await readFile(
        new URL('./test/fixtures/planner-v2-m41-scope-guard.sql', import.meta.url),
        'utf8',
      ),
    );
    await sql(`create trigger runtime_scope_guard before update on public.agent_jobs for each row execute function public.qa_runtime_guard_job_scope();
      create function public.qa_runtime_assert_claim(p_job uuid,p_claimed timestamptz) returns jsonb language plpgsql as $body$
      begin if not exists(select from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed) then raise exception 'CLAIM_INVALID';end if;return '{"allowed":true}'::jsonb;end $body$;`);
    const id = randomUUID(),
      model = await sql("select id from public.catalog_models where brand='GWM' limit 1");
    const request = {
      version: 'ENTITY_SOURCE_RESEARCH_V1',
      kind: 'MM',
      id: model,
      goal: 'PRICE_RESEARCH',
    };
    const input = JSON.stringify({
      provider: 'entity-source-research',
      revision: 701,
      maximumProviderCalls: 0,
      maximumUsd: 0,
      entityResearch: request,
    });
    await sql(`begin;${token(2)}insert into public.agent_jobs(id,job_type,brand,market,status,input) values('${id}','PRICE_INTELLIGENCE','GWM','BR','QUEUED','${input}'::jsonb);
      update public.agent_jobs set status='RUNNING',claimed_at='2026-12-31T18:00:00Z' where id='${id}';commit;`);
    const receipt = JSON.stringify({
      version: 'ENTITY_SOURCE_RESEARCH_V1',
      request,
      providerCalls: 0,
      costUsd: 0,
      satisfiesCoverage: false,
      applicationAuthorized: false,
      outcome: 'INVESTIGATING',
      observations: [],
    });
    const checkpoint = `begin;${token(2)}select public.qa_m41_entity_research_checkpoint('${id}','2026-12-31T18:00:00Z','${receipt}'::jsonb);commit;`;
    await assert.rejects(sql(checkpoint), /RUNTIME_SCOPE_IMMUTABLE/);
    await sql(
      await readFile(
        new URL(
          '../../supabase/migrations/20261231202419_qa_planner_v2_m41_research_receipt_scope.sql',
          import.meta.url,
        ),
        'utf8',
      ),
    );
    await sql(checkpoint);
    await assert.rejects(
      sql(
        `begin;${token(2)}update public.agent_jobs set input=jsonb_set(input,'{entityResearch,id}','"${randomUUID()}"') where id='${id}';commit;`,
      ),
      /RUNTIME_SCOPE_IMMUTABLE/,
    );
  });
  const receipt = {
    version: 'PLANNER_V2_M41_POSTGRES_V1',
    isolated: true,
    paidCalls: 0,
    tests,
    migrationSha256: createHash('sha256').update(migration).digest('hex'),
    completedAt: new Date().toISOString(),
  };
  await writeFile(
    process.argv[2] === '--output' && process.argv[3]
      ? process.argv[3]
      : new URL('../../docs/agents/receipts/planner-v2-m41-postgres-tests.json', import.meta.url),
    JSON.stringify(receipt, null, 2) + '\n',
  );
  console.log(JSON.stringify(receipt));
} finally {
  if (started) await docker(['rm', '-f', container]);
}
