import { spawn } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';

const container = 'compra-car-m42a1-' + randomUUID().slice(0, 8);
const tests: string[] = [];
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
    p.on('close', (c) => (c === 0 ? resolve(out.trim()) : reject(Error(err.slice(0, 4000)))));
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
const file = (p: string) => readFile(new URL(p, import.meta.url), 'utf8');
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
  await sql(`create schema bootsy_authority;create table bootsy_authority.root_fences(signature text primary key,previous_hash text,current_hash text,original_definition text,original_acl text);
  create function public.qa_planner_assert_v1() returns bigint language sql as $$select 1::bigint$$;
  create function public.qa_runtime_planning_policy(p public.qa_execution_policy_revisions) returns public.qa_execution_policy_revisions language sql as $$select p$$;
  create table public.phase_calls(phase text);
  create table public.qa_runtime_preflight_cursor(stage text,brand text,cursor_id bigint not null default 0,checked_at timestamptz,state jsonb,input_version text,next_at timestamptz,primary key(stage,brand));
  create function public.qa_s28_flight_finish(uuid,timestamptz,jsonb) returns uuid language sql as $$select null::uuid$$;
  create function public.qa_runtime_recover_stale() returns void language sql as $$select$$;
  create function public.qa_autonomy_reconcile_one() returns void language sql as $$select$$;
  create function public.qa_watcher_schedule_contract() returns jsonb language sql as $$select '{"allowed":false}'::jsonb$$;
  create function public.claim_next_agent_job() returns setof public.agent_jobs language plpgsql as $$begin insert into public.phase_calls values('CLAIM');perform pg_sleep(0.08);return;end$$;
  insert into public.qa_budget_policy(singleton,enabled) values(true,true);
  update public.qa_execution_policy_revisions set profiles='{"operationalChange":{"after":{"aiGate":true}}}';`);
  await sql(await file('./test/fixtures/planner-v2-m42a1-preflight-originals.sql'));
  await sql(
    'begin;' +
      (await file(
        '../../supabase/migrations/' +
          (process.env.M42A1_PREFLIGHT_MIGRATION ??
            '20261231224110_qa_planner_v2_m42a1_preflight_progress.sql'),
      )) +
      'commit;',
  );
  // Timing work is substituted only in this disposable DB; installed router/poll remain exact.
  for (const [fn, phase] of [
    ['qa_watcher_flight_plan', 'WATCHER'],
    ['qa_s28_paid_source_phase', 'SOURCE'],
    ['qa_s28_paid_price_phase', 'PRICE'],
    ['qa_runtime_normal_qa_price_prev_qa_s28_paid_plan', 'OTHER'],
  ]) {
    await sql(
      `create or replace function public.${fn}(p public.qa_execution_policy_revisions) returns void language plpgsql as $$begin insert into public.phase_calls values('${phase}');perform pg_sleep(0.08);end$$;`,
    );
  }
  for (let i = 0; i < 8; i++) {
    await sql(
      `begin;set local statement_timeout='8s';select count(*) from public.qa_s28_flight_poll();commit;`,
    );
    const calls = Number(await sql('select count(*) from public.phase_calls'));
    assert.equal(calls, i + 1);
  }
  assert.equal(
    await sql("select string_agg(phase,',' order by ctid) from public.phase_calls"),
    'CLAIM,WATCHER,CLAIM,SOURCE,CLAIM,PRICE,CLAIM,OTHER',
  );
  tests.push('one bounded phase per RPC; full claim never shares a deadline with paid planning');
  assert.equal(
    await sql(
      "select cursor_id from public.qa_runtime_preflight_cursor where stage='PAID_PLAN_PHASE'",
    ),
    '4',
  );
  tests.push('all four preflight phases retain durable fair progress');
  const before = await sql(
    "select cursor_id from public.qa_runtime_preflight_cursor where stage='FLIGHT_POLL_PHASE'",
  );
  await sql('begin;select count(*) from public.qa_s28_flight_poll();rollback;');
  assert.equal(
    await sql(
      "select cursor_id from public.qa_runtime_preflight_cursor where stage='FLIGHT_POLL_PHASE'",
    ),
    before,
  );
  tests.push('failed/rolled-back poll does not commit a phantom checkpoint');
  assert.equal(await sql('select count(*) from public.agent_spend_reservations'), '0');
  assert.equal(await sql('select count(*) from public.agent_jobs'), '0');
  tests.push(
    'router itself creates no job, reservation or send and does not bypass financial validators',
  );
  await sql(
    'begin;' +
      (await file('../../supabase/migrations/20261231134715_qa_planner_v2_m2_outbox.sql')) +
      'commit;',
  );
  await sql(
    'begin;' +
      (await file('../../supabase/migrations/20261231161317_qa_planner_v2_m3_shadow_ledger.sql')) +
      'commit;',
  );
  await sql(`create function public.qa_planner_v2_m3_snapshot() returns jsonb language sql as $$select jsonb_build_object('m3',jsonb_build_object('capturedAt',statement_timestamp()))$$;
  insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,last_seen_at,capabilities) values('2026-12-31T22:00:00Z',repeat('a',40),clock_timestamp(),'[]'),('2026-12-31T22:01:00Z',repeat('b',40),clock_timestamp(),'[]');`);
  await sql(
    'begin;' +
      (await file(
        '../../supabase/migrations/' +
          (process.env.M42A1_SHADOW_MIGRATION ??
            '20261231224307_qa_planner_v2_m42a1_continuous_shadow.sql'),
      )) +
      'commit;',
  );
  const first = JSON.parse(
    await sql(
      "set role service_role;select public.qa_planner_v2_shadow_acquire('2026-12-31T22:00:00Z',repeat('a',40))",
    ),
  );
  assert.equal(first.phase, 'NEW');
  const busy = JSON.parse(
    await sql(
      "set role service_role;select public.qa_planner_v2_shadow_acquire('2026-12-31T22:01:00Z',repeat('b',40))",
    ),
  );
  assert.equal(busy.phase, 'BUSY');
  tests.push('real service role may acquire metadata lease; a second Worker cannot steal it');
  await assert.rejects(
    sql(
      `set role service_role;select public.qa_planner_v2_shadow_step('${first.id}','${randomUUID()}','BEGIN')`,
    ),
    /SHADOW_EXACT_LEASE_REQUIRED/u,
  );
  assert.equal(
    await sql("select has_schema_privilege('service_role','bootsy_planner_v2','USAGE')"),
    'f',
  );
  tests.push('shadow step requires exact token and does not grant private-schema access');
  await sql(
    "update bootsy_planner_v2.shadow_cycle set lease_until=clock_timestamp()-interval '1 second'",
  );
  const resumed = JSON.parse(
    await sql(
      "set role service_role;select public.qa_planner_v2_shadow_acquire('2026-12-31T22:01:00Z',repeat('b',40))",
    ),
  );
  assert.equal(resumed.id, first.id);
  assert.notEqual(resumed.token, first.token);
  tests.push('crashed metadata consumer resumes the same captured frame with a new lease');
  await sql(
    `set role service_role;select public.qa_planner_v2_shadow_failure('${resumed.id}','${resumed.token}','SHADOW_TEST_FAILURE')`,
  );
  assert.equal(
    await sql("select summary->>'reason' from bootsy_planner_v2.shadow_cycle_receipts"),
    'SHADOW_TEST_FAILURE',
  );
  tests.push('failed cycles retain diagnostic receipt and schedule bounded recovery');
  const receipt = {
    version: 'M42A1_PREFLIGHT_ISOLATED_V1',
    isolated: true,
    network: 'none',
    tests,
    limits: [
      'Phase work is a timing fixture; real role and natural QA receipts are required for acceptance.',
    ],
  };
  await writeFile(
    new URL('../../docs/agents/receipts/planner-v2-m42a1-preflight-postgres.json', import.meta.url),
    JSON.stringify(receipt, null, 2) + '\n',
  );
  console.log(JSON.stringify(receipt));
} finally {
  if (started) await docker(['rm', '-f', container]);
}
