import { spawn } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { certifyM44Runtime } from './planner-v2-m42a4-runtime-certification';

// Replays only the generated disposable fixture, never a QA database export.
if (process.env.M42A4_REPLAY !== 'ISOLATED_FIXTURE_ONLY')
  throw Error('M44_REPLAY_EXPLICIT_OPT_IN_REQUIRED');
const directory = new URL('../../.local-reports/m42a4/', import.meta.url);
const metadata = JSON.parse(await readFile(new URL('isolated-fixture.json', directory), 'utf8'));
const dump = await readFile(new URL('isolated-fixture.sql', directory), 'utf8');
assert.equal(metadata.version, 'M44_DISPOSABLE_FIXTURE_V1');
assert.equal(createHash('sha256').update(dump).digest('hex'), metadata.sha256);
assert.equal(metadata.qaConnections, 0);
const container = 'compra-car-m44-replay-' + randomUUID().slice(0, 8);
const docker = (args: string[], input = '') =>
  new Promise<string>((resolve, reject) => {
    const p = spawn('docker', args, { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let out = '',
      err = '';
    p.stdout.on('data', (b) => (out += b));
    p.stderr.on('data', (b) => (err += b));
    p.on('error', reject);
    p.on('close', (c) =>
      c === 0
        ? resolve((out + (args[0] === 'logs' ? err : '')).trim())
        : reject(Error(err.slice(0, 4000))),
    );
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
const sql = (q: string) =>
  docker(
    ['exec', '-i', container, 'psql', '-U', 'postgres', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1'],
    q,
  );
try {
  await docker([
    'run',
    '-d',
    '--pull',
    'never',
    '--name',
    container,
    '--network',
    'none',
    '-e',
    'POSTGRES_PASSWORD=local_disposable_only',
    'postgres:17',
  ]);
  let postgresReady = false;
  for (let n = 0; n < 120; n++) {
    try {
      const startup = await docker(['logs', container]);
      if (!startup.includes('PostgreSQL init process complete; ready for start up.'))
        throw Error('DISPOSABLE_POSTGRES_STILL_INITIALIZING');
      await sql('select 1');
      postgresReady = true;
      break;
    } catch {
      await new Promise((r) => setTimeout(r, 250));
    }
  }
  assert.ok(postgresReady, 'DISPOSABLE_POSTGRES_FINAL_SERVER_NOT_READY');
  await sql('create role anon;create role authenticated;create role service_role bypassrls;');
  await sql(dump);
  if (process.env.M42A4_ACTUAL_SOURCES_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { loadM44ActualSources } = await import('./planner-v2-m42a4-actual-sources');
    console.log(JSON.stringify(await loadM44ActualSources(sql, 'MISSING_COMPATIBILITY')));
  } else if (process.env.M42A4_NATIVE_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { certifyM44NativeHandoff } = await import('./planner-v2-m42a4-native-certification');
    const native = await certifyM44NativeHandoff(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-native-handoff.json', import.meta.url),
      JSON.stringify(native, null, 2) + '\n',
    );
    console.log(JSON.stringify(native));
  } else {
    const result = await certifyM44Runtime(
      sql,
      docker,
      container,
      metadata.isolatedOperationalGuard,
    );
    await writeFile(
      new URL(
        '../../docs/agents/receipts/' +
          ('debug' in result
            ? 'planner-v2-m42a4-intake-debug.json'
            : 'planner-v2-m42a4-runtime.json'),
        import.meta.url,
      ),
      JSON.stringify(
        { ...result, fixtureReplay: { sha256: metadata.sha256, producedAt: metadata.completedAt } },
        null,
        2,
      ) + '\n',
    );
    console.log(
      JSON.stringify({
        status: 'PASS',
        fixtureSha256: metadata.sha256,
        imageId: result.imageId,
        jobs: result.jobs.length,
      }),
    );
  }
} finally {
  try {
    await docker(['rm', '-f', container]);
  } catch {
    /* owned disposable container only */
  }
}
