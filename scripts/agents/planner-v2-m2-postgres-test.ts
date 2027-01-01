import { spawn } from 'node:child_process';
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { randomUUID, createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';

const root = fileURLToPath(new URL('../../', import.meta.url));
const container = 'compra-car-planner-v2-m2-' + randomUUID().slice(0, 8);
const endpoint =
  process.platform === 'win32'
    ? 'npipe:////./pipe/dockerDesktopLinuxEngine'
    : 'unix:///var/run/docker.sock';
const tests: { name: string; passed: boolean }[] = [];
async function command(args: string[], input = '') {
  return new Promise<string>((resolve, reject) => {
    const child = spawn('docker', ['--host', endpoint, ...args], {
      cwd: root,
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    let out = '',
      err = '';
    child.stdout.on('data', (b) => (out += b));
    child.stderr.on('data', (b) => (err += b));
    child.on('error', reject);
    child.on('close', (code) =>
      code === 0 ? resolve(out.trim()) : reject(Error(err.slice(0, 2000))),
    );
    child.stdin.on('error', () => {});
    child.stdin.end(input);
  });
}
async function sql(q: string) {
  return command(
    ['exec', '-i', container, 'psql', '-U', 'postgres', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1'],
    q,
  );
}
const literal = (s: string) => "'" + s.replace(/'/g, "''") + "'";
async function count(q = 'select count(*) from bootsy_planner_v2.outbox') {
  return Number(await sql(q));
}
async function test(name: string, fn: () => Promise<void>) {
  await fn();
  tests.push({ name, passed: true });
}
function ack(
  consumer: string,
  event: { event_id: string; entity_revision: number },
  patch: Record<string, unknown> = {},
  digestOverride?: string,
) {
  const receipt = {
    version: 'PLANNER_V2_SHADOW_CONSUMPTION_V1',
    mode: 'SHADOW',
    authority: 'V1',
    executionAuthorized: false,
    eventId: event.event_id,
    entityRevision: event.entity_revision,
    ...patch,
  };
  const digest =
    digestOverride ?? createHash('sha256').update(plannerCanonicalJson(receipt)).digest('hex');
  return `select public.qa_planner_v2_ack(${literal(consumer)},${literal(event.event_id)},'PLANNER_V2_M2',${literal(digest)},${literal(JSON.stringify(receipt))}::jsonb);`;
}
let started = false;
try {
  await command([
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
  for (let i = 0; i < 30; i++) {
    try {
      await sql('select 1;');
      break;
    } catch (e) {
      if (i === 29) throw e;
      await new Promise((r) => setTimeout(r, 200));
    }
  }
  await sql(
    await readFile(new URL('./test/fixtures/planner-v2-m2-bootstrap.sql', import.meta.url), 'utf8'),
  );
  await sql(`insert into public.agent_source_snapshots(market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,semantic_document)
   values('BR','BAIC','https://manufacturer.test/pre-existing','MODEL_PAGE',200,'${'b'.repeat(64)}','${'b'.repeat(64)}','{"text":"existing official source"}');`);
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
  const hardening = await readFile(
    new URL(
      '../../supabase/migrations/20261231135959_qa_planner_v2_m2_semantic_baseline.sql',
      import.meta.url,
    ),
    'utf8',
  );
  await sql('begin;' + hardening.split('-- Pure public read context;')[0] + 'commit;');
  const bounded = await readFile(
    new URL(
      '../../supabase/migrations/20261231142054_qa_planner_v2_m2_bounded_read_context.sql',
      import.meta.url,
    ),
    'utf8',
  );
  await sql(
    'begin;' +
      bounded.slice(
        bounded.indexOf('insert into bootsy_planner_v2.sources'),
        bounded.lastIndexOf('update bootsy_planner_v2.compatibility_revisions'),
      ) +
      'commit;',
  );
  const mids: string[] = [];
  await test('five brands and all domain entity roots capture transactionally', async () => {
    let seed = '';
    for (const [i, brand] of ['BAIC', 'GWM', 'Jeep', 'Kia', 'VW'].entries()) {
      const model = randomUUID(),
        mmv = randomUUID();
      mids.push(mmv);
      seed += `insert into public.catalog_models(id,brand,market,model,status) values('${model}','${brand}','BR','Model ${i}','ACTIVE');
    insert into public.catalog_mmvs(id,model_id,brand,market,model,official_version_label,status) values('${mmv}','${model}','${brand}','BR','Model ${i}','Version','ACTIVE');
    insert into public.products(id,brand,model,version,model_year,mmv_id,is_active,is_public) values(${i + 1},'${brand}','Model ${i}','Version',2027,'${mmv}',true,false);
    insert into public.catalog_mmv_model_years(id,mmv_id,model_year,status) values('${randomUUID()}','${mmv}',2027,'ACTIVE');`;
    }
    await sql('begin;' + seed + 'commit;');
    assert.equal(await count(), 20);
  });
  await test('rollback removes both mutation and event/clock revision', async () => {
    const before = await count();
    await sql('begin;update public.products set is_public=true where id=1;rollback;');
    assert.equal(await count(), before);
    assert.equal(await sql('select is_public from public.products where id=1;'), 'f');
  });
  await test('timestamps and identical updates produce no events', async () => {
    const before = await count();
    await sql('update public.products set updated_at=now(),is_public=is_public where id=1;');
    assert.equal(await count(), before);
  });
  await test('first repeated pre-existing source observation is not a new semantic event', async () => {
    const before = await count();
    await sql(`insert into public.agent_source_snapshots(market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,semantic_document)
     values('BR','BAIC','https://manufacturer.test/pre-existing','MODEL_PAGE',200,'${'b'.repeat(64)}','${'b'.repeat(64)}','{"text":"existing official source"}');`);
    assert.equal(await count(), before);
  });
  await test('HTTP 304 and repeated semantic snapshot, including run/job transport IDs, are noise', async () => {
    const before = await count();
    const hash = 'a'.repeat(64);
    for (const status of [200, 200, 304])
      await sql(`insert into public.agent_source_snapshots(id,market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,semantic_document)
    values('${randomUUID()}','BR','BAIC','https://manufacturer.test/model','MODEL_PAGE',${status},'${hash}','${hash}',
    '${JSON.stringify({ revision: '28G.1', text: 'official unchanged text', commercial: { jobId: randomUUID(), runId: randomUUID() } })}');`);
    assert.equal(await count(), before + 1);
  });
  await test('concurrent edits of different rows serialize entity revisions without gaps', async () => {
    const before = await count();
    await Promise.all(
      [1, 2].map((n) =>
        sql(
          `begin;insert into public.product_specs(product_id,equipment_id,value) values(1,${n},${n});select pg_sleep(0.15);commit;`,
        ),
      ),
    );
    assert.equal(await count(), before + 2);
    assert.equal(
      await count(
        `select count(*) from (select entity_key,count(*) n,max(entity_revision) m from bootsy_planner_v2.outbox group by entity_key)t where n<>m;`,
      ),
      0,
    );
  });
  await test('concurrent five-brand edits preserve isolation', async () => {
    const before = await count();
    await Promise.all(
      [1, 2, 3, 4, 5].map((id) => sql(`update public.products set is_public=true where id=${id};`)),
    );
    assert.equal(await count(), before + 5);
  });
  await test('per-entity read returns only next pending revision; consumer failure does not lose delivery', async () => {
    const a = await sql("select public.qa_planner_v2_pending('test-replay',100);");
    const b = await sql("select public.qa_planner_v2_pending('test-replay',100);");
    assert.equal(a, b);
    const events = JSON.parse(a) as { entity_key: string; entity_revision: number }[];
    assert.equal(new Set(events.map((e) => e.entity_key)).size, events.length);
    assert(events.every((e) => e.entity_revision === 1));
  });
  await test('a later commit remains pending after another entity was already acknowledged', async () => {
    const slow = sql(`begin;
      insert into public.products(id,brand,model,version,model_year,is_active,is_public)
      values(100,'BAIC','Late commit','Version',2027,true,false);
      select pg_advisory_xact_lock(280002);select pg_sleep(1);commit;`);
    let entered = false;
    for (let i = 0; i < 50; i++) {
      if (
        await count(
          "select count(*) from pg_locks where locktype='advisory' and objid=280002 and granted;",
        )
      ) {
        entered = true;
        break;
      }
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    assert(entered, 'late transaction must reach the uncommitted event checkpoint');
    await sql(`insert into public.products(id,brand,model,version,model_year,is_active,is_public)
      values(101,'GWM','Early commit','Version',2027,true,false);`);
    const first = JSON.parse(
      await sql("select public.qa_planner_v2_pending('test-late-commit',100);"),
    );
    assert(!first.some((e: { entity_ref: { id: string } }) => e.entity_ref.id === '100'));
    const early = first.find((e: { entity_ref: { id: string } }) => e.entity_ref.id === '101');
    assert(early);
    await sql(ack('test-late-commit', early));
    await slow;
    const later = JSON.parse(
      await sql("select public.qa_planner_v2_pending('test-late-commit',100);"),
    );
    assert(later.some((e: { entity_ref: { id: string } }) => e.entity_ref.id === '100'));
    assert(!later.some((e: { entity_ref: { id: string } }) => e.entity_ref.id === '101'));
  });
  const events = JSON.parse(
    await sql(
      "select jsonb_agg(to_jsonb(e) order by entity_revision) from bootsy_planner_v2.outbox e where entity_ref->>'kind'='PRODUCT' and entity_ref->>'id'='1';",
    ),
  );
  await test('out-of-order acknowledgement is rejected', async () => {
    await assert.rejects(sql(ack('test-order', events[1])), /OUT_OF_ORDER/);
  });
  await test('adulterated receipt and execution authorization are rejected', async () => {
    await assert.rejects(
      sql(ack('test-invalid', events[0], {}, '0'.repeat(64))),
      /DIGEST_MISMATCH/,
    );
    await assert.rejects(
      sql(ack('test-invalid', events[0], { executionAuthorized: true })),
      /ACK_INVALID/,
    );
    assert.equal(
      await count(
        "select count(*) from bootsy_planner_v2.shadow_receipts where consumer_id='test-invalid';",
      ),
      0,
    );
  });
  await test('concurrent replay creates exactly one immutable receipt', async () => {
    await Promise.all([
      sql(ack('test-idempotent', events[0])),
      sql(ack('test-idempotent', events[0])),
    ]);
    assert.equal(
      await count(
        "select count(*) from bootsy_planner_v2.shadow_receipts where consumer_id='test-idempotent';",
      ),
      1,
    );
  });
  await test('acknowledgement rollback preserves pending event', async () => {
    await sql('begin;' + ack('test-rollback', events[0]) + 'rollback;');
    assert.equal(
      await count(
        "select count(*) from bootsy_planner_v2.shadow_receipts where consumer_id='test-rollback';",
      ),
      0,
    );
  });
  await test('capture failure aborts the original mutation rather than losing its event', async () => {
    const before = await count();
    await assert.rejects(
      sql(
        "begin;set local request.headers='invalid-json';update public.products set is_public=false where id=1;commit;",
      ),
      /invalid input syntax/,
    );
    assert.equal(await count(), before);
    assert.equal(await sql('select is_public from public.products where id=1;'), 't');
  });
  await test('anon/authenticated cannot read or forge events/receipts', async () => {
    assert.equal(
      await sql("select has_schema_privilege('authenticated','bootsy_planner_v2','USAGE');"),
      'f',
    );
    assert.equal(
      await sql(
        "select has_function_privilege('anon','public.qa_planner_v2_ack(text,uuid,text,text,jsonb)','EXECUTE');",
      ),
      'f',
    );
  });
  await test('delete and relink retain previous scope without deleting event history', async () => {
    await sql(
      `update public.products set mmv_id='${mids[1]}' where id=1;delete from public.products where id=5;`,
    );
    const row = JSON.parse(
      await sql(
        "select to_jsonb(e) from bootsy_planner_v2.outbox e where source_table='products' and entity_ref->>'id'='1' order by entity_revision desc limit 1;",
      ),
    );
    assert.equal(row.previous_scope.mmvId, mids[0]);
    assert.equal(row.current_scope.mmvId, mids[1]);
    assert.equal(
      await count(
        "select count(*) from bootsy_planner_v2.outbox where operation='DELETE' and entity_ref->>'id'='5';",
      ),
      1,
    );
  });
  await test('rollback of capture activation preserves history and V1 tables', async () => {
    const before = await count();
    await sql(
      'begin;update bootsy_planner_v2.sources set enabled=false;update public.products set is_public=false where id=1;rollback;',
    );
    assert.equal(await count(), before);
    assert.equal(
      await count('select count(*) from bootsy_planner_v2.sources where not enabled;'),
      0,
    );
  });
  await test('compatibility changes are captured transactionally while activation timestamps are noise', async () => {
    await sql(
      `update public.qa_execution_policy_revisions set profiles='{"brandControls":{"BAIC":{"enabled":true},"GWM":{"enabled":true},"JEEP":{"enabled":true},"KIA":{"enabled":true},"VOLKSWAGEN":{"enabled":true}}}' where version=701;`,
    );
    const before = await count();
    await sql(
      `insert into bootsy_planner_v2.compatibility_revisions(contract_id,revision,capabilities) values('test','M2','[]');`,
    );
    assert.equal(await count(), before + 5);
    await sql(
      `update bootsy_planner_v2.compatibility_revisions set activated_at=clock_timestamp() where contract_id='test';`,
    );
    assert.equal(await count(), before + 5);
    await sql(
      `begin;update bootsy_planner_v2.compatibility_revisions set revision='rolled-back' where contract_id='test';rollback;`,
    );
    assert.equal(await count(), before + 5);
  });
  await test('Spec dictionary changes are captured without creating commercial identities', async () => {
    const before = await count();
    const products = await count('select count(*) from public.products;');
    await sql('insert into public.unit_conversions default values;');
    assert.equal(await count(), before + 1);
    assert.equal(await count('select count(*) from public.products;'), products);
  });
  await test('Watcher leases are noise but source failure and recovery are facts', async () => {
    const before = await count();
    await sql(
      "insert into public.watcher_source_state(source_id,consecutive_failures) values('fixture-source',0);",
    );
    await sql(
      "update public.watcher_source_state set lease_owner='other',lease_expires_at=now()+interval '1 minute',state_version=2 where source_id='fixture-source';",
    );
    assert.equal(await count(), before);
    await sql(
      "update public.watcher_source_state set last_failure_code='HTTP_503',consecutive_failures=1 where source_id='fixture-source';",
    );
    assert.equal(await count(), before + 1);
    await sql(
      "update public.watcher_source_state set last_failure_code=null,consecutive_failures=0 where source_id='fixture-source';",
    );
    assert.equal(await count(), before + 2);
  });
  await test('worker heartbeat and capability ordering do not create new capability facts', async () => {
    const before = await count();
    await sql(
      `insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,capabilities,last_seen_at) values(now(),'fixture-commit','["A","B"]',now());`,
    );
    assert.equal(await count(), before + 1);
    await sql(
      `update public.qa_runtime_worker_capabilities set last_seen_at=clock_timestamp(),capabilities='["B","A"]' where commit_sha='fixture-commit';`,
    );
    assert.equal(await count(), before + 1);
  });
  const report = {
    version: 'PLANNER_V2_M2_POSTGRES_TEST_V1',
    database: await sql('show server_version;'),
    isolation: 'disposable local container, no network, no QA data',
    tests,
    events: await count(),
    sourceTables: await count('select count(*) from bootsy_planner_v2.sources;'),
    financialRows: await count('select count(*) from public.agent_spend_reservations;'),
  };
  await mkdir(new URL('../../docs/agents/receipts/', import.meta.url), { recursive: true });
  await writeFile(
    new URL('../../docs/agents/receipts/planner-v2-m2-postgres-tests.json', import.meta.url),
    JSON.stringify(report, null, 2) + '\n',
  );
  console.log(JSON.stringify(report));
} finally {
  if (started) await command(['rm', '--force', container]);
}
