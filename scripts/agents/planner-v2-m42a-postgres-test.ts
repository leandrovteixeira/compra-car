import { spawn } from 'node:child_process';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { randomUUID, createHash } from 'node:crypto';
import assert from 'node:assert/strict';

// No network, project URL, secrets, external providers or operational QA connections.
const container = 'compra-car-m42a-' + randomUUID().slice(0, 8);
const tests: string[] = [];
const receiptMilestone = process.env.M42A4_CERTIFICATION === '1' ? 'm42a4' : 'm42a3';
const lit = (s: string) => "'" + s.replace(/'/gu, "''") + "'";
async function docker(args: string[], input = ''): Promise<string> {
  return new Promise((resolve, reject) => {
    const p = spawn('docker', args, { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let out = '',
      err = '';
    p.stdout.on('data', (b) => {
      out += b;
    });
    p.stderr.on('data', (b) => {
      err += b;
    });
    p.on('error', reject);
    p.on('close', (code) =>
      code === 0
        ? resolve((out + (args[0] === 'logs' ? err : '')).trim())
        : reject(Error(err.slice(0, 4000))),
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
const json = async (q: string) => JSON.parse(await sql(q));
const file = (p: string) => readFile(new URL(p, import.meta.url), 'utf8');
async function test(name: string, f: () => Promise<void>) {
  await f();
  tests.push(name);
}
const migrations = [
  '20261231134715_qa_planner_v2_m2_outbox.sql',
  '20261231161317_qa_planner_v2_m3_shadow_ledger.sql',
  '20261231190122_qa_planner_v2_m41_authority_fence.sql',
];
const boot = '2026-12-31T22:00:00Z';
const commit = 'a'.repeat(40);
const headers = `select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V2","x-bootsy-epoch":"2"}',true);`;
const call = (q: string) => sql('begin;' + headers + q + ';commit;');
const callJson = async (q: string) => JSON.parse((await call(q)).split('\n').at(-1)!);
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
  await sql(await file('./test/fixtures/planner-v2-m2-bootstrap.sql'));
  await sql(`create table public.qa_execution_authorizations(job_id uuid primary key,reservation_id uuid,policy_version bigint,request_hash text,maximum_usd numeric,attempted_at timestamptz default now());
    create table public.qa_openai_send_decisions(job_id uuid,result text);
    grant all on public.agent_jobs to service_role;`);
  for (const name of migrations)
    await sql('begin;' + (await file('../../supabase/migrations/' + name)) + 'commit;');
  await sql(await file('./test/fixtures/planner-v2-m41-runtime.sql'));
  await sql(
    'begin;' +
      (await file(
        '../../supabase/migrations/20261231191155_qa_planner_v2_m41_entity_research.sql',
      )) +
      'commit;',
  );
  await sql(
    'begin;' +
      (await file(
        '../../supabase/migrations/20261231193653_qa_planner_v2_m41_product_active_scope.sql',
      )) +
      'commit;',
  );
  await sql(
    await file('../../supabase/migrations/20261231195129_qa_planner_v2_m41_legacy_scope_guard.sql'),
  );
  await sql(
    `create table bootsy_authority.root_fences(signature text primary key,current_hash text,disposition text);`,
  );
  await sql(
    await file('../../supabase/migrations/20261231214149_qa_planner_v2_m42a_invoker_boundary.sql'),
  );
  await sql(await file('./test/fixtures/planner-v2-m42a-fences.sql'));
  await sql(
    `create trigger qa_s28_guard_agent_job before insert or update on public.agent_jobs for each row execute function public.qa_s28_guard_agent_job();`,
  );
  await sql(await file('./test/fixtures/planner-v2-m42a-qa_runtime_assert_claim.sql'));
  await sql(await file('./test/fixtures/planner-v2-m41-scope-guard.sql'));
  await sql(
    await file(
      '../../supabase/migrations/20261231202419_qa_planner_v2_m41_research_receipt_scope.sql',
    ),
  );
  const readinessName =
    process.env.M42A_MIGRATION ?? '20261231215820_qa_planner_v2_m42a_readiness.sql';
  const migration = await file('../../supabase/migrations/' + readinessName);
  await sql('begin;' + migration + 'commit;');
  if (process.env.M42A1_EXECUTION_MIGRATION) {
    await sql('create table public.qa_financial_baseline(singleton boolean primary key);');
    await sql(await file('./test/fixtures/planner-v2-m42a1-execution-originals.sql'));
    await sql(
      'begin;' +
        (await file('../../supabase/migrations/' + process.env.M42A1_EXECUTION_MIGRATION)) +
        'commit;',
    );
    if (process.env.M42A1_REQUEST_MIGRATION) {
      await sql('create role authenticator;');
      await sql(
        'begin;' +
          (await file('../../supabase/migrations/' + process.env.M42A1_REQUEST_MIGRATION)) +
          'commit;',
      );
      if (process.env.M42A1_READONLY_MIGRATION) {
        await sql(
          'begin;' +
            (await file('../../supabase/migrations/' + process.env.M42A1_READONLY_MIGRATION)) +
            'commit;',
        );
        if (process.env.M42A3_CERTIFICATION === '1') {
          await sql(
            'begin;' +
              (await file(
                '../../supabase/migrations/20270101023019_qa_planner_v2_m42a3_admitted_recovery.sql',
              )) +
              'commit;',
          );
        }
        await test('STABLE RPC fence permits read-only POST and still rejects stale epoch', async () => {
          await sql(
            "begin read only;set local role service_role;set local request.method='POST';select public.qa_planner_api_pre_request();rollback;",
          );
          await assert.rejects(
            sql(
              `begin read only;set local role service_role;set local request.method='POST';select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"2"}',true);select public.qa_planner_api_pre_request();rollback;`,
            ),
            /PLANNER_AUTHORITY_STALE/u,
          );
        });
      }
      await sql(
        "begin;set local role authenticated;set local request.method='POST';select public.qa_planner_api_pre_request();rollback;",
      );
      await assert.rejects(
        sql(
          `begin;set local role service_role;set local request.method='POST';select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"2"}',true);select public.qa_planner_api_pre_request();rollback;`,
        ),
        /PLANNER_AUTHORITY_STALE/u,
      );
    }
  }
  await test('QA phase guard refuses materialization and claim, even for postgres', async () => {
    await assert.rejects(
      sql(`select public.qa_planner_v2_materialize('${randomUUID()}',1)`),
      /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
    );
    await assert.rejects(
      sql(`select public.qa_planner_v2_claim('${boot}','${commit}')`),
      /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
    );
    assert.equal(await sql('select count(*) from public.agent_jobs'), '0');
  });
  await test('RPC grants do not expose private schema or authenticated dispatch', async () => {
    assert.equal(
      await sql("select has_schema_privilege('service_role','bootsy_planner_v2','USAGE')"),
      'f',
    );
    assert.equal(
      await sql(
        "select has_function_privilege('authenticated','public.qa_planner_v2_claim(timestamptz,text)','EXECUTE')",
      ),
      'f',
    );
    await assert.rejects(
      sql(`set role service_role;select public.qa_planner_v2_claim('${boot}','${commit}')`),
      /M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN/u,
    );
  });
  // ONLY this disposable DB rehearses future V2 authority. This is NOT a deployable migration.
  // Actual read-only policy/calendar/heartbeat contracts are loaded below; only their data are fixtures.
  await sql(`alter table bootsy_authority.control drop constraint control_authority_check;
    update bootsy_authority.control set authority='V2',epoch=2,revision=2;
    create or replace function bootsy_planner_v2.assert_operational() returns bigint language plpgsql security definer set search_path='' as $f$
    declare c bootsy_authority.control;h jsonb;begin
      select * into strict c from bootsy_authority.control where singleton for share;
      h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
      if c.authority<>'V2' or h->>'x-bootsy-protocol' is distinct from c.protocol or h->>'x-bootsy-authority' is distinct from c.authority or h->>'x-bootsy-epoch' is distinct from c.epoch::text then raise exception 'V2_STALE_PRODUCER';end if;
      return c.epoch;end $f$;
    create function public.claim_next_agent_job() returns void language plpgsql as $f$begin raise exception 'V1_PLANNER_CALLED';end$f$;
    update public.qa_execution_policy_revisions set actor_id='${randomUUID()}',paused=false,global_slots=1,brand_slots=1,
    profiles='{"brandControls":{"BAIC":{"enabled":true},"GWM":{"enabled":true},"JEEP":{"enabled":true},"KIA":{"enabled":true},"VOLKSWAGEN":{"enabled":true},"FORD":{"enabled":false}},"agentSchedules":{"PRICE_INTELLIGENCE":{"autoRun":true},"SPEC_INTELLIGENCE":{"autoRun":true}},"brandPlanner":{}}';
    insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,capabilities,last_seen_at) values('${boot}','${commit}','["ENTITY_SOURCE_RESEARCH_V1","RUNTIME_ADMISSION_V1"]',clock_timestamp());
    insert into bootsy_planner_v2.ledger_frames(id,metadata,captured_at,expected_count,digest,status) values('${randomUUID()}','{"version":"PLANNER_V2_M3_FRAME_V1","mode":"SHADOW","authority":"V1","executionAuthorized":false}',now(),1,repeat('a',64),'COMPLETE');`);
  await sql(await file('./test/fixtures/planner-v2-m42a-admission-readers.sql'));
  const obligations: string[] = [];
  for (const brand of ['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN']) {
    const model = randomUUID();
    await sql(`insert into public.catalog_models(id,brand,market,model,status) values('${model}','${brand}','BR','Canonical model','ACTIVE');
      insert into public.catalog_mmvs(id,brand,market,model,status) values('${model}','${brand}','BR','Canonical model','ACTIVE');`);
    for (const kind of ['MM', 'MMV']) {
      const id = randomUUID();
      obligations.push(id);
      const entity = { kind, id: model, brand, market: 'BR' };
      const goal = kind === 'MM' ? 'PRICE_RESEARCH' : 'SPEC_RESEARCH';
      const decision = {
        state: 'READY',
        isObligation: true,
        workRequired: true,
        policyVersion: 701,
        entity,
        workKey: brand + kind,
        factsRevision: 'facts-' + id,
        evidenceRevision: 'UNMAPPED',
        financialClass: 'ZERO_PROVIDER',
        capability: 'ENTITY_SOURCE_RESEARCH@V1',
      };
      await sql(
        `insert into bootsy_planner_v2.obligations(id,goal_key,entity_ref,goal,decision,frame_id,snapshot_at) select '${id}','${id}',${lit(JSON.stringify(entity))},'${goal}',${lit(JSON.stringify(decision))},id,clock_timestamp() from bootsy_planner_v2.ledger_frames limit 1;`,
      );
    }
  }
  // Seed mutations above deliberately produce FactChanges; reconcile this fixture frontier.
  await sql(
    `insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id) select o.event_id,o.entity_key,o.entity_revision,f.id from bootsy_planner_v2.outbox o cross join bootsy_planner_v2.ledger_frames f;`,
  );
  await test('five brands prepare MM and MMV research without any product/MY', async () => {
    for (const id of obligations) {
      const r = await json(`select public.qa_planner_v2_prepare_job('${id}',1)`);
      assert.equal(r.executionAuthorized, false);
      assert.equal(r.maximumUsd, 0);
      assert.equal(r.admission.allowed, true);
      assert.equal(r.admission.financialPreflightRequired, false);
    }
    assert.equal(await sql('select count(*) from public.products'), '0');
  });
  await test('atomic concurrent admission is idempotent by immutable work key', async () => {
    const rows = await Promise.all([
      callJson(`select public.qa_planner_v2_materialize('${obligations[0]}',1)`),
      callJson(`select public.qa_planner_v2_materialize('${obligations[0]}',1)`),
    ]);
    assert.equal(rows[0].jobId, rows[1].jobId);
    assert.equal(await sql('select count(*) from public.agent_jobs'), '1');
    assert.equal(
      await sql("select count(*) from bootsy_planner_v2.dispatch_receipts where event='ADMITTED'"),
      '1',
    );
  });
  await test('rollback loses neither a committed binding nor leaks an uncommitted job', async () => {
    const before = await sql('select count(*) from public.agent_jobs');
    await sql(
      `begin;${headers}select public.qa_planner_v2_materialize('${obligations[1]}',1);rollback;`,
    );
    assert.equal(await sql('select count(*) from public.agent_jobs'), before);
  });
  await test('closed window blocks admission through existing runtime contract', async () => {
    const r = JSON.parse(
      (
        await sql(`begin;${headers}
      update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentSchedules,SPEC_INTELLIGENCE,autoRun}','false');
      insert into bootsy_planner_v2.ledger_event_receipts(event_id,entity_key,entity_revision,frame_id) select o.event_id,o.entity_key,o.entity_revision,f.id from bootsy_planner_v2.outbox o cross join bootsy_planner_v2.ledger_frames f on conflict do nothing;
      select public.qa_planner_v2_materialize('${obligations[1]}',1);rollback;`)
      )
        .split('\n')
        .at(-1)!,
    );
    assert.equal(r.admitted, false);
    assert.equal(r.admission.reason, 'SCHEDULE_WAIT');
  });
  await test('old V1 producer and old epoch cannot materialize V2 work', async () => {
    await assert.rejects(
      sql(`select public.qa_planner_v2_materialize('${obligations[1]}',1)`),
      /V2_STALE_PRODUCER/u,
    );
    await assert.rejects(
      call(`select public.qa_planner_assert_v1()`),
      /PLANNER_V2_DISPATCH_FORBIDDEN/u,
    );
  });
  await test('crash/rollback during claim leaves job and exact lease atomic', async () => {
    await sql(`begin;${headers}select public.qa_planner_v2_claim('${boot}','${commit}');rollback;`);
    assert.equal(await sql("select count(*) from public.agent_jobs where status='RUNNING'"), '0');
    assert.equal(await sql('select count(*) from bootsy_planner_v2.job_leases'), '0');
  });
  if (process.env.M42A3_CERTIFICATION === '1') {
    await test('reconciled DISPATCHED revision resumes the immutable admitted job after a crash', async () => {
      const id = obligations[0];
      const result = JSON.parse(
        (
          await sql(`begin;${headers}
        update bootsy_planner_v2.obligations set revision=revision+1,
          decision=jsonb_set(decision,'{state}','"DISPATCHED"') where id='${id}';
        select public.qa_planner_v2_claim('${boot}','${commit}');rollback;`)
        )
          .split('\n')
          .at(-1)!,
      );
      assert.ok(result.job);
      assert.equal(
        result.job.id,
        await sql(`select job_id from bootsy_planner_v2.job_bindings where obligation_id='${id}'`),
      );
      assert.equal(await sql('select count(*) from bootsy_planner_v2.job_leases'), '0');
    });
    await test('four cancelled admissions consume no execution attempts and cannot bypass a lease', async () => {
      const id = obligations[0];
      const expression = `begin;${headers}
        do $cycle$ declare n integer;rev bigint;begin
          for n in 1..4 loop
            update bootsy_planner_v2.obligations set revision=revision+1,
              decision=jsonb_set(decision,'{factsRevision}',to_jsonb('changed-facts-'||n)) where id='${id}' returning revision into rev;
            perform bootsy_planner_v2.reconcile_admitted(4);
            perform public.qa_planner_v2_materialize('${id}',rev);
          end loop;
        end $cycle$;
        select jsonb_build_object('ordinal',(select max(attempt) from bootsy_planner_v2.job_bindings where obligation_id='${id}'),
          'executions',(select count(*) from bootsy_planner_v2.job_leases),
          'sends',(select count(*) from public.qa_openai_send_decisions));rollback;`;
      const result = JSON.parse((await sql(expression)).split('\n').at(-1)!);
      assert.equal(result.ordinal, 5);
      assert.equal(result.executions, 0);
      assert.equal(result.sends, 0);
      await assert.rejects(
        sql(`begin;${headers}update public.agent_jobs set status='FAILED',
        error='{"code":"V2_ADMISSION_SUPERSEDED"}' where id=(select job_id from bootsy_planner_v2.job_bindings where obligation_id='${id}');commit;`),
        /V2_EXACT_LEASE_REQUIRED/u,
      );
    });
  }
  let claim: { leaseToken: string; job: { id: string } };
  await test('two concurrent Workers share the one global slot and never call V1 planner', async () => {
    await call(`select public.qa_planner_v2_materialize('${obligations[2]}',1)`);
    const rows = await Promise.all([
      callJson(`select public.qa_planner_v2_claim('${boot}','${commit}')`),
      callJson(`select public.qa_planner_v2_claim('${boot}','${commit}')`),
    ]);
    assert.equal(rows.filter((r) => r.job).length, 1);
    claim = rows.find((r) => r.job)!;
    assert.equal(await sql("select count(*) from public.agent_jobs where status='RUNNING'"), '1');
  });
  await test('exact lease requires token, epoch, boot, commit and claim time', async () => {
    await call(
      `select public.qa_planner_v2_lease('${claim.job.id}','${claim.leaseToken}','${boot}','${commit}')`,
    );
    await assert.rejects(
      call(
        `select public.qa_planner_v2_lease('${claim.job.id}','${randomUUID()}','${boot}','${commit}')`,
      ),
      /V2_EXACT_LEASE_REQUIRED/u,
    );
    await assert.rejects(
      call(
        `select public.qa_planner_v2_lease('${claim.job.id}','${claim.leaseToken}','${boot}','${'b'.repeat(40)}')`,
      ),
      /V2_EXACT_LEASE_REQUIRED/u,
    );
  });
  await test('frozen scope and binding reject mutation even with service authority', async () => {
    await assert.rejects(
      call(`update public.agent_jobs set brand='FORD' where id='${claim.job.id}'`),
      /V2_FROZEN_JOB_MISMATCH/u,
    );
    await assert.rejects(
      sql(`update bootsy_planner_v2.job_bindings set epoch=9 where job_id='${claim.job.id}'`),
      /V2_JOB_BINDING_IMMUTABLE/u,
    );
  });
  await test('existing executor context/checkpoint completes without equating COMPLETED to coverage', async () => {
    const context = await callJson(
      `select public.qa_m41_entity_research_context('${claim.job.id}',(select claimed_at from public.agent_jobs where id='${claim.job.id}'))`,
    );
    const receipt = {
      version: 'ENTITY_SOURCE_RESEARCH_V1',
      request: context.request,
      providerCalls: 0,
      costUsd: 0,
      satisfiesCoverage: false,
      applicationAuthorized: false,
      outcome: 'SOURCE_UNAVAILABLE',
      observations: [],
    };
    await call(
      `select public.qa_m41_entity_research_checkpoint('${claim.job.id}',(select claimed_at from public.agent_jobs where id='${claim.job.id}'),${lit(JSON.stringify(receipt))})`,
    );
    const r = await callJson(
      `select public.qa_planner_v2_finish('${claim.job.id}','${claim.leaseToken}','${boot}','${commit}')`,
    );
    assert.equal(r.satisfiesCoverage, false);
    assert.equal(r.outcome, 'SOURCE_UNAVAILABLE');
    assert.deepEqual(
      await callJson(
        `select public.qa_planner_v2_finish('${claim.job.id}','${claim.leaseToken}','${boot}','${commit}')`,
      ),
      r,
    );
    claim = await callJson(`select public.qa_planner_v2_claim('${boot}','${commit}')`);
    assert.ok(claim.job);
  });
  await test('crash before any exposure permits only bounded delayed zero-provider attempts', async () => {
    const job = claim.job.id;
    await sql(
      `update bootsy_planner_v2.job_leases set expires_at=clock_timestamp()-interval '1 millisecond' where job_id='${job}'`,
    );
    const r = await callJson(`select public.qa_planner_v2_recover('${job}')`);
    assert.equal(r.state, 'RETRY_WAIT');
    const ob = await sql(
      `select obligation_id from bootsy_planner_v2.job_bindings where job_id='${job}'`,
    );
    const replay = await callJson(`select public.qa_planner_v2_materialize('${ob}',1)`);
    assert.equal(replay.jobId, job);
    await sql(
      `update bootsy_planner_v2.job_leases set retry_at=clock_timestamp()-interval '1 second' where job_id='${job}'`,
    );
    const retry = await callJson(`select public.qa_planner_v2_materialize('${ob}',1)`);
    assert.equal(retry.attempt, 2);
    assert.notEqual(retry.jobId, job);
  });
  await test('five brands progress fairly with MM price and MMV spec research', async () => {
    for (const id of obligations) await call(`select public.qa_planner_v2_materialize('${id}',1)`);
    const brands: string[] = [];
    for (let i = 0; i < 9; i++) {
      claim = await callJson(`select public.qa_planner_v2_claim('${boot}','${commit}')`);
      assert.ok(claim.job);
      const context = await callJson(
        `select public.qa_m41_entity_research_context('${claim.job.id}',(select claimed_at from public.agent_jobs where id='${claim.job.id}'))`,
      );
      brands.push(context.brand);
      if (i === 8) break; // Leave this exact lease for the exposure/crash regression.
      const receipt = {
        version: 'ENTITY_SOURCE_RESEARCH_V1',
        request: context.request,
        providerCalls: 0,
        costUsd: 0,
        satisfiesCoverage: false,
        applicationAuthorized: false,
        outcome: 'SOURCE_UNAVAILABLE',
        observations: [],
      };
      await call(
        `select public.qa_m41_entity_research_checkpoint('${claim.job.id}',(select claimed_at from public.agent_jobs where id='${claim.job.id}'),${lit(JSON.stringify(receipt))})`,
      );
      await call(
        `select public.qa_planner_v2_finish('${claim.job.id}','${claim.leaseToken}','${boot}','${commit}')`,
      );
    }
    assert.equal(new Set(brands).size, 5);
    assert.equal(new Set(brands.slice(0, 5)).size, 5);
    assert.equal(await sql('select count(*) from public.products'), '0');
  });
  await test('expired lease preserves UNKNOWN/send exposure, no automatic paid replay', async () => {
    await sql(`-- Only a pre-existing financial exposure fixture; never an authorization path.
      alter table public.agent_spend_reservations disable trigger qa_m41_financial_fence;
      alter table public.qa_openai_send_decisions disable trigger qa_m41_financial_fence;
      insert into public.agent_spend_reservations(id,job_id,status,amount_usd) values('${randomUUID()}','${claim.job.id}','UNKNOWN',0.01);
      insert into public.qa_openai_send_decisions(job_id,result) values('${claim.job.id}','ALLOWED');
      alter table public.agent_spend_reservations enable trigger qa_m41_financial_fence;
      alter table public.qa_openai_send_decisions enable trigger qa_m41_financial_fence;
      update bootsy_planner_v2.job_leases set expires_at=clock_timestamp()-interval '1 millisecond' where job_id='${claim.job.id}';`);
    const r = await callJson(`select public.qa_planner_v2_recover('${claim.job.id}')`);
    assert.equal(r.state, 'RECONCILIATION_REQUIRED');
    assert.equal(r.replayedSend, false);
    assert.equal(
      await sql("select count(*) from public.agent_spend_reservations where status='UNKNOWN'"),
      '1',
    );
    assert.equal(
      await sql("select count(*) from public.qa_openai_send_decisions where result='ALLOWED'"),
      '1',
    );
  });
  await test('paid, stale and incomplete contracts are explicit blockers', async () => {
    const id = obligations[3];
    await sql(
      `update bootsy_planner_v2.obligations set decision=jsonb_set(decision,'{financialClass}','"PREFLIGHT_REQUIRED"') where id='${id}'`,
    );
    await assert.rejects(
      sql(`select public.qa_planner_v2_prepare_job('${id}',1)`),
      /V2_EXECUTION_CONTRACT_NOT_CERTIFIED/u,
    );
    await assert.rejects(
      call(`select public.qa_planner_v2_materialize('${obligations[4]}',2)`),
      /V2_OBLIGATION_REVISION_CONFLICT/u,
    );
    await sql(
      `update bootsy_planner_v2.obligations set decision=decision-'state' where id='${obligations[4]}'`,
    );
    await assert.rejects(
      sql(`select public.qa_planner_v2_prepare_job('${obligations[4]}',1)`),
      /V2_OBLIGATION_STALE_OR_NOT_READY/u,
    );
  });
  await test('new facts require frontier reconciliation before admission', async () => {
    await sql(
      `update public.catalog_models set model='Changed official identity' where brand='BAIC'`,
    );
    await assert.rejects(
      sql(`select public.qa_planner_v2_prepare_job('${obligations[5]}',1)`),
      /V2_FACT_FRONTIER_RECONCILIATION_REQUIRED/u,
    );
  });
  if (process.env.M42A3_CERTIFICATION === '1') {
    const { certifyMetadataEpochs } = await import('./planner-v2-m42a3-metadata-certification');
    const metadata = await certifyMetadataEpochs(sql, boot, commit);
    await writeFile(
      new URL(
        `../../docs/agents/receipts/planner-v2-${receiptMilestone}-metadata.json`,
        import.meta.url,
      ),
      JSON.stringify(metadata, null, 2) + '\n',
    );
    const { certifyIndependentMyOptions } =
      await import('./planner-v2-m42a3-options-certification');
    const receipt = await certifyIndependentMyOptions(sql);
    await writeFile(
      new URL(
        `../../docs/agents/receipts/planner-v2-${receiptMilestone}-my-options.json`,
        import.meta.url,
      ),
      JSON.stringify(receipt, null, 2) + '\n',
    );
    console.log(JSON.stringify(receipt));
  }
  if (process.env.M42A4_CERTIFICATION === '1') {
    const { certifyM44Recovery } = await import('./planner-v2-m42a4-recovery-certification');
    const recovery = await certifyM44Recovery(sql, headers);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-recovery.json', import.meta.url),
      JSON.stringify(recovery, null, 2) + '\n',
    );
    console.log(JSON.stringify(recovery));
  }
  if (process.env.M42A2_CERTIFICATION === '1') {
    await sql(await file('./test/fixtures/planner-v2-m42a2-finance.sql'));
    await sql(await file('./test/fixtures/planner-v2-m42a2-fipe-readers.sql'));
    await sql(await file('./test/fixtures/planner-v2-m42a2-completion.sql'));
    const { certifyExecutionContracts } = await import('./planner-v2-m42a2-certification');
    const certification = await certifyExecutionContracts(sql, boot, commit);
    await writeFile(
      new URL(
        process.env.M42A3_CERTIFICATION === '1'
          ? `../../docs/agents/receipts/planner-v2-${receiptMilestone}-execution-postgres.json`
          : '../../docs/agents/receipts/planner-v2-m42a2-execution-postgres.json',
        import.meta.url,
      ),
      JSON.stringify(certification, null, 2) + '\n',
    );
    console.log(JSON.stringify(certification));
    if (certification.failed) process.exitCode = 1;
  }
  const isolatedOperationalGuard =
    process.env.M42A4_RUNTIME === '1' || process.env.M42A4_CERTIFICATION === '1'
      ? await sql(
          "select pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure)",
        )
      : '';
  if (process.env.M42A3_FACT_CERTIFICATION === '1') {
    const { certifyFactBoundaries } = await import('./planner-v2-m42a3-fact-certification');
    const facts = await certifyFactBoundaries(sql);
    await writeFile(
      new URL(
        `../../docs/agents/receipts/planner-v2-${receiptMilestone}-facts.json`,
        import.meta.url,
      ),
      JSON.stringify(facts, null, 2) + '\n',
    );
    console.log(JSON.stringify(facts));
  }
  if (process.env.M42A4_CERTIFICATION === '1') {
    const { certifyM44Cas } = await import('./planner-v2-m42a4-cas-certification');
    const cas = await certifyM44Cas(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-cas.json', import.meta.url),
      JSON.stringify(cas, null, 2) + '\n',
    );
    console.log(JSON.stringify(cas));
    const { certifyM44Manual } = await import('./planner-v2-m42a4-manual-certification');
    const manual = await certifyM44Manual(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-manual.json', import.meta.url),
      JSON.stringify(manual, null, 2) + '\n',
    );
    console.log(JSON.stringify(manual));
    const { certifyM44Watcher } = await import('./planner-v2-m42a4-watcher-certification');
    const watcher = await certifyM44Watcher(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-watcher.json', import.meta.url),
      JSON.stringify(watcher, null, 2) + '\n',
    );
    console.log(JSON.stringify(watcher));
    const { certifyM44NativeHandoff } = await import('./planner-v2-m42a4-native-certification');
    const native = await certifyM44NativeHandoff(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-native-handoff.json', import.meta.url),
      JSON.stringify(native, null, 2) + '\n',
    );
    console.log(JSON.stringify(native));
    const { certifyM44Outcomes } = await import('./planner-v2-m42a4-outcome-certification');
    const outcomes = await certifyM44Outcomes(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-outcomes.json', import.meta.url),
      JSON.stringify(outcomes, null, 2) + '\n',
    );
    console.log(JSON.stringify(outcomes));
    const { certifyM44PreparationDenials } =
      await import('./planner-v2-m42a4-preparation-certification');
    // Explicit initial state for the next disposable group; real QA is never connected here.
    await sql("update bootsy_authority.control set authority='V2',epoch=2,revision=2");
    const preparation = await certifyM44PreparationDenials(sql, isolatedOperationalGuard);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-preparation.json', import.meta.url),
      JSON.stringify(preparation, null, 2) + '\n',
    );
    console.log(JSON.stringify(preparation));
    const { certifyM44NativeScopes } = await import('./planner-v2-m42a4-scope-certification');
    console.log(JSON.stringify(await certifyM44NativeScopes(sql)));
    const { certifyM44FipeRpc } = await import('./planner-v2-m42a4-fipe-rpc-certification');
    const fipeRpc = await certifyM44FipeRpc(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-fipe-rpc.json', import.meta.url),
      JSON.stringify(fipeRpc, null, 2) + '\n',
    );
    console.log(JSON.stringify(fipeRpc));
    const { certifyM44IdentityScope } =
      await import('./planner-v2-m42a4-identity-scope-certification');
    console.log(JSON.stringify(await certifyM44IdentityScope(sql)));
    const { certifyM44FipeContext } = await import('./planner-v2-m42a4-fipe-context-certification');
    console.log(JSON.stringify(await certifyM44FipeContext(sql)));
    const { certifyM44BrandGate } = await import('./planner-v2-m42a4-brand-gate-certification');
    console.log(JSON.stringify(await certifyM44BrandGate(sql)));
    const { installM44ReviewProjection } =
      await import('./planner-v2-m42a4-review-projection-certification');
    console.log(JSON.stringify(await installM44ReviewProjection(sql)));
  }
  if (process.env.M42A4_RUNTIME === '1') {
    const cache = new URL('../../.local-reports/m42a4/', import.meta.url);
    await mkdir(cache, { recursive: true });
    const dump = await docker([
      'exec',
      container,
      'pg_dump',
      '-U',
      'postgres',
      '--no-owner',
      'postgres',
    ]);
    await writeFile(new URL('isolated-fixture.sql', cache), dump);
    await writeFile(
      new URL('isolated-fixture.json', cache),
      JSON.stringify(
        {
          version: 'M44_DISPOSABLE_FIXTURE_V1',
          sha256: createHash('sha256').update(dump).digest('hex'),
          isolatedOperationalGuard,
          sourceSha: process.env.M42A4_SOURCE_SHA ?? null,
          qaConnections: 0,
          providerCalls: 0,
          completedAt: new Date().toISOString(),
        },
        null,
        2,
      ),
    );
    const { certifyM44Runtime } = await import('./planner-v2-m42a4-runtime-certification');
    const runtime = await certifyM44Runtime(sql, docker, container, isolatedOperationalGuard);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-runtime.json', import.meta.url),
      JSON.stringify(runtime, null, 2) + '\n',
    );
    console.log(JSON.stringify(runtime));
  }
  const receipt = {
    version: 'PLANNER_V2_M42A_POSTGRES_V1',
    isolated: true,
    network: process.env.M42A4_RUNTIME === '1' ? 'internal' : 'none',
    tests,
    actualProviderCalls: 0,
    operationalQaConnections: 0,
    adapterFixtures: ['fixture policy/source/heartbeat rows; actual QA reader definitions'],
    futureAuthorityGuard: 'ISOLATED_TEST_REPLACEMENT_NOT_DEPLOYABLE',
    migrationSha256: createHash('sha256').update(migration).digest('hex'),
    completedAt: new Date().toISOString(),
  };
  await writeFile(
    process.env.M42A3_CERTIFICATION === '1'
      ? new URL(
          `../../docs/agents/receipts/planner-v2-${receiptMilestone}-regression-postgres.json`,
          import.meta.url,
        )
      : process.env.M42A2_CERTIFICATION === '1'
        ? new URL(
            '../../docs/agents/receipts/planner-v2-m42a2-regression-postgres.json',
            import.meta.url,
          )
        : process.env.M42A1_EXECUTION_MIGRATION
          ? new URL(
              '../../docs/agents/receipts/planner-v2-m42a1-execution-postgres.json',
              import.meta.url,
            )
          : new URL(
              '../../docs/agents/receipts/planner-v2-m42a-postgres-tests.json',
              import.meta.url,
            ),
    JSON.stringify(receipt, null, 2) + '\n',
  );
  console.log(JSON.stringify(receipt));
} finally {
  if (started) await docker(['rm', '-f', container]);
}
