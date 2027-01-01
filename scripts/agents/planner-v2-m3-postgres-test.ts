import { spawn } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { randomUUID, createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';
import { planPlannerV2, type PlannerTarget } from '@compra-car/core/planner-v2';

const container = 'compra-car-m3-' + randomUUID().slice(0, 8);
const tests: { name: string; passed: boolean }[] = [];
const lit = (s: string) => "'" + s.replace(/'/g, "''") + "'";
const hash = (s: string) => createHash('sha256').update(s).digest('hex');
async function docker(args: string[], input = ''): Promise<string> {
  return new Promise((resolve, reject) => {
    const p = spawn('docker', args, { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let o = '',
      e = '';
    p.stdout.on('data', (b) => (o += b));
    p.stderr.on('data', (b) => (e += b));
    p.on('error', reject);
    p.on('close', (c) => (c === 0 ? resolve(o.trim()) : reject(Error(e.slice(0, 3000)))));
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
async function test(name: string, f: () => Promise<void>) {
  await f();
  tests.push({ name, passed: true });
}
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
  for (let i = 0; i < 40; i++) {
    try {
      await sql('select 1');
      break;
    } catch (e) {
      if (i === 39) throw e;
      await new Promise((r) => setTimeout(r, 100));
    }
  }
  await sql(
    await readFile(new URL('./test/fixtures/planner-v2-m2-bootstrap.sql', import.meta.url), 'utf8'),
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20261231134715_qa_planner_v2_m2_outbox.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20261231161317_qa_planner_v2_m3_shadow_ledger.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const policyHash = await sql(
    'select md5(row_to_json(p)::text) from public.qa_execution_policy_revisions p order by version desc limit 1',
  );
  await sql(
    'begin;' +
      (await readFile(
        new URL(
          '../../supabase/migrations/20261231162418_qa_planner_v2_m3_import_recovery.sql',
          import.meta.url,
        ),
        'utf8',
      )) +
      'commit;',
  );
  const raw = JSON.parse(
    await readFile(
      new URL('../../docs/agents/receipts/planner-v2-m2-compatible-qa.json', import.meta.url),
      'utf8',
    ),
  );
  // Use one shape from the approved canonical core, with a deterministic synthetic fixture target.
  const { normalizePlannerV2M2 } = await import('@compra-car/adapter-supabase/planner-v2-shadow');
  const base = normalizePlannerV2M2(raw).snapshot.targets.find(
    (t: PlannerTarget) => t.entity.kind === 'MM',
  )!;
  function frame(time: string, state?: 'SATISFIED') {
    const d = structuredClone(planPlannerV2([{ ...base, obligationOwner: undefined }], time)[0]!);
    if (state) {
      (d as unknown as { state: string }).state = state;
    }
    const item = {
      key: '0:' + d.projectionKey,
      kind: 'PROJECTION',
      data: { decision: d, ownerDecision: d },
    };
    return {
      id: randomUUID(),
      items: [item],
      meta: {
        version: 'PLANNER_V2_M3_FRAME_V1',
        mode: 'SHADOW',
        authority: 'V1',
        executionAuthorized: false,
        capturedAt: time,
        policyHash,
        policyVersion: 701,
        count: 1,
        digest: hash(hash(plannerCanonicalJson(item))),
        frontier: [],
      },
    };
  }
  const begin = (f: ReturnType<typeof frame>) =>
    sql(`select public.qa_planner_v2_m3_begin('${f.id}',${lit(JSON.stringify(f.meta))});`);
  const stage = (f: ReturnType<typeof frame>) =>
    sql(`select public.qa_planner_v2_m3_stage('${f.id}',${lit(JSON.stringify(f.items))});`);
  const seal = (f: ReturnType<typeof frame>) =>
    sql(`select public.qa_planner_v2_m3_seal('${f.id}');`);
  const step = (f: ReturnType<typeof frame>, after = '', limit = 1) =>
    json(`select public.qa_planner_v2_m3_step('${f.id}',${lit(after)},${limit});`);
  const a = frame('2026-12-31T10:00:00.000Z');
  await test('migration exposes metadata only; V1 authority and shadow are immutable', async () => {
    await assert.rejects(
      sql("update bootsy_planner_v2.ledger_control set authority='V2'"),
      /check constraint/,
    );
    assert.equal(await sql('select count(*) from public.agent_jobs'), '0');
  });
  await test('frame begin and bounded staging replay are idempotent', async () => {
    await begin(a);
    await begin(a);
    await stage(a);
    await stage(a);
    assert.equal(await sql('select count(*) from bootsy_planner_v2.ledger_stage'), '1');
  });
  await test('same ID with changed input is rejected', async () => {
    await assert.rejects(
      begin({ ...a, meta: { ...a.meta, digest: '0'.repeat(64) } }),
      /IDEMPOTENCY_CONFLICT/,
    );
  });
  await test('seal requires exact immutable manifest and canonical owner', async () => {
    const x = frame('2026-12-31T09:00:00.000Z');
    await begin(x);
    await assert.rejects(seal(x), /MANIFEST_INCOMPLETE/);
    await seal(a);
  });
  await test('a rejected UTF-8 import remains auditable and exact hashes alone permit reuse', async () => {
    const broken = frame('2026-12-31T10:01:00.000Z');
    await begin(broken);
    await stage(broken);
    await sql(`select public.qa_planner_v2_m3_quarantine('${broken.id}','UTF8_TRANSFER_MISMATCH')`);
    await assert.rejects(seal(broken), /QUARANTINED/);
    const restored = { ...broken, id: randomUUID() };
    await begin(restored);
    const key = broken.items[0]!.key,
      digest = hash(plannerCanonicalJson(broken.items[0]));
    const zero = await json(
      `select public.qa_planner_v2_m3_reuse('${broken.id}','${restored.id}',${lit(JSON.stringify([{ key, digest: '0'.repeat(64) }]))})`,
    );
    assert.equal(zero.reused, 0);
    const valid = await json(
      `select public.qa_planner_v2_m3_reuse('${broken.id}','${restored.id}',${lit(JSON.stringify([{ key, digest }]))})`,
    );
    assert.equal(valid.reused, 1);
    await seal(restored);
    assert.equal(
      await sql(
        `select blocked_reason from bootsy_planner_v2.ledger_frames where id='${broken.id}'`,
      ),
      'UTF8_TRANSFER_MISMATCH',
    );
  });
  await test('COMPLETED or a checkpoint cannot substitute satisfaction proof', async () => {
    const x = frame('2026-12-31T11:00:00.000Z', 'SATISFIED');
    await begin(x);
    await assert.rejects(stage(x), /SATISFACTION_PROOF_REQUIRED/);
  });
  await test('rollback does not advance cursor or partially create obligations', async () => {
    await sql(`begin;select public.qa_planner_v2_m3_step('${a.id}','',1);rollback;`);
    assert.equal(await sql('select count(*) from bootsy_planner_v2.obligations'), '0');
    assert.equal(
      await sql(`select processed from bootsy_planner_v2.ledger_frames where id='${a.id}'`),
      '0',
    );
  });
  await test('concurrent retries process a cursor once with one stable obligation ID', async () => {
    const rs = await Promise.all([step(a), step(a)]);
    assert(rs.some((r) => r.status === 'COMPLETE'));
    assert.equal(await sql('select count(*) from bootsy_planner_v2.obligations'), '1');
    assert.equal(await sql('select count(*) from bootsy_planner_v2.ledger_evaluations'), '1');
  });
  await test('future cursor cannot skip unprocessed work and NULL/unbounded limits fail', async () => {
    const b = frame('2026-12-31T12:00:00.000Z');
    await begin(b);
    await stage(b);
    await seal(b);
    await assert.rejects(step(b, 'zzz'), /CURSOR_CONFLICT/);
    await assert.rejects(
      sql(`select public.qa_planner_v2_m3_step('${b.id}','',null)`),
      /BOUND_REQUIRED/,
    );
  });
  await test('newer event frame wins over an older backfill still in progress', async () => {
    const old = frame('2026-12-31T13:00:00.000Z'),
      next = frame('2026-12-31T14:00:00.000Z');
    for (const f of [old, next]) {
      await begin(f);
      await stage(f);
      await seal(f);
    }
    await step(next);
    await step(old);
    assert.equal(await sql('select frame_id from bootsy_planner_v2.obligations'), next.id);
    assert.equal(await sql('select count(*) from bootsy_planner_v2.obligations'), '1');
  });
  await test('pause rollback preserves all history and prevents further materialization', async () => {
    const n = await sql('select count(*) from bootsy_planner_v2.ledger_evaluations');
    await sql('select public.qa_planner_v2_m3_pause(true)');
    await assert.rejects(step(a), /SHADOW_PAUSED/);
    assert.equal(await sql('select count(*) from bootsy_planner_v2.ledger_evaluations'), n);
    await sql('select public.qa_planner_v2_m3_pause(false)');
  });
  await test('anon/authenticated cannot write or read ledger; service only gets explicit RPCs', async () => {
    await assert.rejects(
      sql('begin;set local role anon;select public.qa_planner_v2_m3_pause(false);rollback;'),
      /permission denied/,
    );
    await assert.rejects(
      sql(
        'begin;set local role service_role;select * from bootsy_planner_v2.obligations;rollback;',
      ),
      /permission denied/,
    );
    await sql(
      'begin;set local role service_role;select public.qa_planner_v2_m3_pause(false);rollback;',
    );
  });
  await test('events created during backfill survive until a frame includes their frontier', async () => {
    await sql(
      "insert into public.products(id,brand,model,version,model_year,is_active,is_public) values(900,'GWM','Model','Version',2027,true,false)",
    );
    const before = await json(`select public.qa_planner_v2_m3_consume('${a.id}',100)`);
    assert(before.pending > 0);
    assert.equal(before.consumed, 0);
    const next = frame('2026-12-31T15:00:00.000Z');
    next.meta.frontier = await json(
      "select jsonb_agg(jsonb_build_object('key',entity_key,'revision',revision,'factsVersion',facts_version)) from bootsy_planner_v2.entity_clock",
    );
    await begin(next);
    await stage(next);
    await seal(next);
    await step(next);
    const after = await json(`select public.qa_planner_v2_m3_consume('${next.id}',100)`);
    assert.equal(after.pending, 0);
    assert.equal(after.consumed, 1);
    assert.equal(
      (await json(`select public.qa_planner_v2_m3_consume('${next.id}',100)`)).consumed,
      0,
    );
  });
  await test('scope removal gets an explicit exemption and re-entry reuses the original obligation', async () => {
    const oldId = await sql('select id from bootsy_planner_v2.obligations');
    const f = frame('2026-12-31T16:00:00.000Z');
    const d = structuredClone(f.items[0]!.data.decision);
    const entity = { ...d.entity, id: 'another-model' };
    const key = JSON.stringify([
      JSON.stringify([entity.market, entity.brand, entity.kind, entity.id]),
      d.goal,
    ]);
    const other = { ...d, entity, goalKey: key, projectionKey: key };
    f.items = [
      { key: '0:' + key, kind: 'PROJECTION', data: { decision: other, ownerDecision: other } },
    ];
    f.meta.digest = hash(hash(plannerCanonicalJson(f.items[0])));
    await begin(f);
    await stage(f);
    await seal(f);
    await step(f);
    assert.equal(
      await sql(
        `select count(*) from bootsy_planner_v2.ledger_scope_exemptions where frame_id='${f.id}'`,
      ),
      '1',
    );
    const reentry = frame('2026-12-31T16:00:01.000Z');
    await begin(reentry);
    await stage(reentry);
    await seal(reentry);
    await step(reentry);
    assert.equal(
      await sql(`select id from bootsy_planner_v2.obligations where goal_key=${lit(d.goalKey)}`),
      oldId,
    );
  });
  await test('isolated cutover/rollback fences stale actors under concurrent admission without sends', async () => {
    // Simulation-only namespace. These tables/functions are NEVER installed in QA.
    await sql(`create schema rehearsal;
  create table rehearsal.authority(singleton boolean primary key,actor text,epoch bigint);
  insert into rehearsal.authority values(true,'V1',1);
  create table rehearsal.receipts(work_key text primary key,actor text,epoch bigint);
  create function rehearsal.admit(w text,a text,e bigint) returns boolean language plpgsql as $$ begin
  perform 1 from rehearsal.authority where actor=a and epoch=e for update;
  if not found then return false;end if;
  insert into rehearsal.receipts values(w,a,e) on conflict do nothing;return found;end $$;
  create function rehearsal.switch(a text,e bigint,b text) returns boolean language plpgsql as $$ begin
  update rehearsal.authority set actor=b,epoch=epoch+1 where actor=a and epoch=e;return found;end $$;`);
    const r = await Promise.all([
      sql("select rehearsal.switch('V1',1,'DRAINING')"),
      sql("select rehearsal.switch('V1',1,'DRAINING')"),
    ]);
    assert.deepEqual(r.sort(), ['f', 't']);
    assert.equal(await sql("select rehearsal.admit('work','V1',1)"), 'f');
    assert.equal(await sql("select rehearsal.switch('DRAINING',2,'V2')"), 't');
    const both = await Promise.all([
      sql("select rehearsal.admit('work','V2',3)"),
      sql("select rehearsal.admit('work','V2',3)"),
    ]);
    assert.deepEqual(both.sort(), ['f', 't']);
    await sql(
      "select rehearsal.switch('V2',3,'DRAINING');select rehearsal.switch('DRAINING',4,'V1')",
    );
    assert.equal(await sql("select rehearsal.admit('late','V2',3)"), 'f');
    assert.equal(await sql("select rehearsal.admit('work','V1',5)"), 'f');
    assert.equal(await sql('select count(*) from public.agent_spend_reservations'), '0');
    assert.equal(await sql('select count(*) from public.agent_jobs'), '0');
  });
  const receipt = {
    version: 'PLANNER_V2_M3_POSTGRES_TEST_V1',
    database: await sql('show server_version'),
    isolation:
      'disposable Docker network none; no QA mutations; authority rehearsal is simulation only',
    tests,
    financialRows: await sql('select count(*) from public.agent_spend_reservations'),
    jobs: await sql('select count(*) from public.agent_jobs'),
  };
  await writeFile(
    process.argv[2] === '--output' && process.argv[3]
      ? process.argv[3]
      : new URL('../../docs/agents/receipts/planner-v2-m3-postgres-tests.json', import.meta.url),
    JSON.stringify(receipt, null, 2) + '\n',
  );
  console.log(JSON.stringify(receipt));
} finally {
  if (started) await docker(['rm', '--force', container]);
}
