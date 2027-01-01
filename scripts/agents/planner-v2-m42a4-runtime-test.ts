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
        : reject(Error(err.slice(-4000))),
    );
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
const sql = (q: string) =>
  docker(
    ['exec', '-i', container, 'psql', '-U', 'postgres', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1'],
    'set client_min_messages=warning;' + q,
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
  if (process.env.M42A4_RELEASE_ASSET_ONLY === 'EXPLICIT_ISOLATED_CERTIFICATION') {
    const { certifyM44ReleaseAsset } =
      await import('./planner-v2-m42a4-release-asset-certification');
    const receipt = await certifyM44ReleaseAsset(sql, docker, container);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-release-asset.json', import.meta.url),
      JSON.stringify(receipt, null, 2) + '\n',
    );
    console.log(JSON.stringify(receipt));
  } else if (process.env.M42A4_PREPARATION_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { seedM44Runtime } = await import('./planner-v2-m42a4-runtime-fixture');
    await seedM44Runtime(sql);
    await sql(metadata.isolatedOperationalGuard);
    const { certifyM44PreparationDenials } =
      await import('./planner-v2-m42a4-preparation-certification');
    const preparation = await certifyM44PreparationDenials(sql);
    await writeFile(
      new URL('../../docs/agents/receipts/planner-v2-m42a4-preparation.json', import.meta.url),
      JSON.stringify(preparation, null, 2) + '\n',
    );
    console.log(JSON.stringify(preparation));
  } else if (process.env.M42A4_NATIVE_RUNTIME === 'EXPLICIT_ISOLATED_REHEARSAL') {
    const { certifyM44NativeRuntime } = await import('./planner-v2-m42a4-native-runtime');
    const native = await certifyM44NativeRuntime(
      sql,
      docker,
      container,
      metadata.isolatedOperationalGuard,
    );
    console.log(JSON.stringify({ version: native.version, certified: native.certified }));
  } else if (process.env.M42A4_OUTCOME_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { loadM44ActualSources } = await import('./planner-v2-m42a4-actual-sources');
    await loadM44ActualSources(sql, 'MISSING_COMPATIBILITY');
    const { certifyM44Outcomes } = await import('./planner-v2-m42a4-outcome-certification');
    console.log(JSON.stringify(await certifyM44Outcomes(sql)));
  } else if (process.env.M42A4_NATIVE_SOURCES_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { certifyM44NativeHandoff } = await import('./planner-v2-m42a4-native-certification');
    await certifyM44NativeHandoff(sql);
    const { seedM44NativeSources } = await import('./planner-v2-m42a4-native-source-fixture');
    const native = await seedM44NativeSources(sql);
    const { certifyM44NativeScopes } = await import('./planner-v2-m42a4-scope-certification');
    console.log(JSON.stringify(await certifyM44NativeScopes(sql, true)));
    const { certifyM44IdentityScope } =
      await import('./planner-v2-m42a4-identity-scope-certification');
    console.log(JSON.stringify(await certifyM44IdentityScope(sql, true)));
    const { certifyM44FipeContext } = await import('./planner-v2-m42a4-fipe-context-certification');
    console.log(JSON.stringify(await certifyM44FipeContext(sql, true)));
    const { certifyM44BrandGate } = await import('./planner-v2-m42a4-brand-gate-certification');
    console.log(JSON.stringify(await certifyM44BrandGate(sql)));
    if (process.env.M42A4_NATIVE_READER === 'REAL_MVCC_READERS') {
      const { restoreM44NativeReaders } = await import('./planner-v2-m42a4-native-source-fixture');
      const reader = await restoreM44NativeReaders(sql);
      const snapshot = await sql(
        'begin;set local statement_timeout=\'8s\';update bootsy_authority.control set authority=\'V1\',epoch=1,revision=1;select set_config(\'request.headers\',\'{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}\',true);select public.qa_planner_v2_m3_snapshot();rollback;',
      );
      await writeFile(
        new URL('../../.local-reports/m42a4/native-reader-probe.txt', import.meta.url),
        snapshot,
      );
      console.log(JSON.stringify(reader));
    }
    await writeFile(
      new URL(
        '../../docs/agents/receipts/planner-v2-m42a4-native-source-fixture.json',
        import.meta.url,
      ),
      JSON.stringify(native, null, 2) + '\n',
    );
    console.log(
      JSON.stringify({
        version: native.version,
        brandOptions: native.sourceResults.brandOptions,
        mmvOptions: native.sourceResults.mmvOptions,
        yearOptions: native.sourceResults.yearOptions?.length,
        fipeEligibility: native.sourceResults.fipe?.eligibility,
        priceWire: !!native.sourceResults.price?.wire,
        specWire: !!native.sourceResults.spec?.wire,
        fipeProbesBeforeYear: native.sourceResults.fipeProbesBeforeYear,
      }),
    );
  } else if (process.env.M42A4_V1_POLL_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
    const { loadM44ActualSources } = await import('./planner-v2-m42a4-actual-sources');
    await loadM44ActualSources(sql, 'MISSING_COMPATIBILITY');
    await sql(
      "do $spy$ begin if position('V1_PLANNER_CALLED' in pg_get_functiondef('public.claim_next_agent_job()'::regprocedure))=0 then raise exception 'V1_POLL_PROBE_EXPECTED_ONLY_THE_KNOWN_SPY';end if;drop function public.claim_next_agent_job();end $spy$;",
    );
    await sql(
      await readFile(
        new URL('./test/fixtures/planner-v2-m42a4-v1-runtime-originals.sql', import.meta.url),
        'utf8',
      ),
    );
    await sql(
      `begin;set local statement_timeout='8s';update bootsy_authority.control set authority='V1',epoch=1,revision=1;select set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}',true);select * from public.claim_next_agent_job();rollback;`,
    );
    console.log(
      JSON.stringify({
        version: 'M44_V1_POLL_STRUCTURAL_PROBE_V1',
        isolated: true,
        qaConnections: 0,
        providerCalls: 0,
        rolledBack: true,
      }),
    );
  } else if (process.env.M42A4_ACTUAL_SOURCES_ONLY === 'EXPLICIT_ISOLATED_DEBUG') {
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
