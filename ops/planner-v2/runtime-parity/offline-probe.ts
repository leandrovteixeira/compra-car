import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync, mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { execFileSync, spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { configuredPlannerAuthority } from '../../../packages/core/src/agents/planner-authority';

const service = process.argv[2],
  profile = process.argv[3];
assert.ok(['V1/1', 'V1/5'].includes(profile));
const [authority, epoch] = profile.split('/');
const token = configuredPlannerAuthority(authority, epoch, true);
assert.throws(() => configuredPlannerAuthority(undefined, undefined, true));
const identity = JSON.parse(
  readFileSync('/app/ops/planner-v2/runtime-parity/identity.json', 'utf8'),
);
assert.equal(identity.service, service);
const execute = (cmd: string, args: string[], input?: Uint8Array) =>
  execFileSync(cmd, args, { input, timeout: 60000, maxBuffer: 20000000 });
const scratch = mkdtempSync(join(tmpdir(), 'bootsy-parity-'));
const results: Record<string, unknown> = {};
function fixturePdf() {
  const stream = Array.from(
    { length: 150 },
    (_, i) =>
      `BT /F1 8 Tf ${30 + (i % 10) * 55} ${750 - Math.floor(i / 10) * 20} Td (WORD${i}) Tj ET`,
  ).join('\n');
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    ...[6, 7].map(
      (n) =>
        `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents ${n} 0 R >>`,
    ),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    ...[0, 1].map(() => `<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`),
  ];
  let pdf = '%PDF-1.4\n';
  const offsets = [0];
  objects.forEach((o, i) => {
    offsets.push(Buffer.byteLength(pdf));
    pdf += `${i + 1} 0 obj\n${o}\nendobj\n`;
  });
  const xref = Buffer.byteLength(pdf);
  pdf +=
    `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n` +
    offsets
      .slice(1)
      .map((n) => String(n).padStart(10, '0') + ' 00000 n \n')
      .join('') +
    `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(pdf);
}
async function main() {
  try {
    writeFileSync(join(scratch, 'permission.txt'), 'offline');
    assert.equal(readFileSync(join(scratch, 'permission.txt'), 'utf8'), 'offline');
    results.permissions = { uid: process.getuid?.(), cwd: process.cwd(), tmpWritable: true };
    results.tsx = execute('pnpm', ['--filter', '@compra-car/agents', 'exec', 'tsx', '--version'])
      .toString()
      .trim();
    const fixtureEnv = {
      APP_ENV: 'qa',
      SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
      NEXT_PUBLIC_SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
      SUPABASE_SERVER_KEY: 'offline-fixture-not-a-key',
      RAILWAY_GIT_COMMIT_SHA: identity.sha,
    };
    if (service === 'worker') {
      const { verifyWorker } = await import('../../../scripts/agents/s28-worker-preflight');
      const policy = {
        version: 701,
        mode: 'SUPERVISED' as const,
        paused: false,
        enabled: true,
        slots: 1,
        brandSlots: 1,
        month: 10,
        day: 0.1,
        agentDay: 0.1,
      };
      let gateCalls = 0;
      const result = await verifyWorker(
        async () => policy,
        async (input) => {
          assert.equal(
            String(input),
            fixtureEnv.SUPABASE_URL + '/rest/v1/rpc/qa_s28_gate_openai_send',
          );
          gateCalls++;
          return Response.json('AUTHORIZATION_REQUIRED');
        },
        fixtureEnv,
      );
      assert.equal(gateCalls, 1);
      results.workerWrapper = { result, fixtureGateCalls: gateCalls, externalProviderCalls: 0 };
    }
    if (service === 'web') {
      const wrapperPath = '/app/scripts/agents/s28c-flight-policy-startup.mjs';
      const { verifyFlightPolicyStartup } = await import(wrapperPath);
      let reads = 0;
      const result = await verifyFlightPolicyStartup(
        fixtureEnv,
        identity.sha,
        async (input: string) => {
          reads++;
          return Response.json(
            input.includes('qa_budget_policy')
              ? [{ enabled: true }]
              : [
                  {
                    version: 701,
                    mode: 'SUPERVISED',
                    paused: false,
                    month_usd: 10,
                    day_usd: 0.1,
                    agent_day_usd: 0.1,
                    global_slots: 1,
                    brand_slots: 1,
                  },
                ],
          );
        },
      );
      assert.equal(reads, 2);
      results.webWrapper = { result, fixtureReads: reads };
    }
    if (service === 'worker') {
      const { commercialBrowserExecutable } =
        await import('../../../scripts/agents/commercial-controlled-browser');
      assert.equal(commercialBrowserExecutable(), '/usr/bin/chromium');
      const require = createRequire('/app/scripts/agents/package.json');
      const { chromium } = require('playwright-core');
      const browser = await chromium.launch({
        executablePath: commercialBrowserExecutable(),
        headless: true,
        args: ['--disable-dev-shm-usage'],
      });
      try {
        const page = await browser.newPage();
        await page.route('**/*', (route: { abort(): Promise<void> }) => route.abort());
        await page.setContent(
          '<html><body><div id="price"></div><script>document.querySelector("#price").textContent="FIXTURE 129900"</script></body></html>',
        );
        assert.equal(await page.locator('#price').innerText(), 'FIXTURE 129900');
        results.chromium = { version: browser.version(), fixtureRendered: true };
      } finally {
        await browser.close();
      }
      const pdf = fixturePdf();
      const { extractFordPdfGeometry27 } =
        await import('../../../scripts/agents/ford-xls-coordinate-probe');
      const geometry = await extractFordPdfGeometry27(pdf);
      assert.ok(geometry.words.length >= 100);
      const { renderFordMatrixRegions27 } =
        await import('../../../scripts/agents/ford-xls-raster-regions');
      const crops = await renderFordMatrixRegions27(pdf);
      assert.equal(crops.length, 3);
      const { commercialPdfText } = await import('../../../scripts/agents/commercial-pdf-text');
      assert.match(await commercialPdfText(pdf), /WORD0/u);
      for (const binary of [
        '/usr/lib/chromium/chromium',
        '/usr/bin/pdftotext',
        '/usr/bin/pdftoppm',
      ])
        assert.doesNotMatch(execute('ldd', [binary]).toString(), /not found/u);
      results.poppler = {
        textVersion: spawnSync('pdftotext', ['-v'], { encoding: 'utf8' })
          .stderr.trim()
          .split('\n')[0],
        words: geometry.words.length,
        crops: crops.map((c) => ({ region: c.region, bytes: c.imagePng.length })),
        unpdf: true,
        sharedLibrariesResolved: true,
      };
    } else {
      for (const binary of ['chromium', 'pdftotext', 'pdftoppm'])
        assert.notEqual(spawnSync('sh', ['-c', 'command -v ' + binary]).status, 0);
      results.extraWorkerBinariesAbsent = true;
    }
    if (service === 'web') {
      const require = createRequire('/app/apps/web/package.json');
      const React = require('react');
      const pdf = await import(require.resolve('@react-pdf/renderer'));
      const bytes = await pdf.renderToBuffer(
        React.createElement(
          pdf.Document,
          null,
          React.createElement(
            pdf.Page,
            null,
            React.createElement(pdf.Text, null, 'OFFLINE FIXTURE'),
          ),
        ),
      );
      assert.equal(bytes.subarray(0, 4).toString(), '%PDF');
      const nextRequire = createRequire(require.resolve('next/package.json'));
      const sharp = nextRequire('sharp');
      assert.ok(
        (
          await sharp({ create: { width: 2, height: 2, channels: 3, background: 'white' } })
            .png()
            .toBuffer()
        ).length > 0,
      );
      results.webNative = { reactPdf: true, sharp: true };
    }
    if (service === 'scheduler' || service === 'consumer') {
      const env = {
        ...process.env,
        ...fixtureEnv,
        WATCHER_ENVIRONMENT: 'qa',
        WATCHER_QA_PROJECT_REF: 'shfsjyjxmgwnlexmdkcs',
        WATCHER_SCHEDULER_ENQUEUE_ENABLED: 'true',
        BOOTSY_PARITY_TRANSPORT: 'LOCAL_FIXTURE_ONLY',
        NODE_OPTIONS: '--import=/app/ops/planner-v2/runtime-parity/offline-transport.mjs',
      };
      if (service === 'scheduler') assert.equal(process.env.WATCHER_SCHEDULER_CONTRACT, 'RECOVERY_V1');
      const args = [
        '--filter',
        '@compra-car/agents',
        'exec',
        'tsx',
        service === 'scheduler' ? 'watcher-scheduler-cli.ts' : 'watcher-schedule-consumer-cli.ts',
        ...(service === 'consumer' ? ['--once'] : []),
      ];
      const run = spawnSync('pnpm', args, { env, encoding: 'utf8', timeout: 30000 });
      assert.equal(run.status, 0, run.stderr);
      assert.match(run.stdout, service === 'scheduler' ? /"inserted":0/u : /"processed":0/u);
      results.watcherCli = {
        stdout: run.stdout.trim(),
        fixtureTransport: true,
        realDatabaseCalls: 0,
      };
    }
    if (service === 'ai-worker') {
      assert.equal(process.env.WATCHER_AI_AUTOMATION_ENABLED, 'false');
      const env = {
        ...process.env,
        APP_ENV: 'qa',
        SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
        WATCHER_AI_PROJECT_REF: 'shfsjyjxmgwnlexmdkcs',
        WATCHER_AI_AUTOMATION_ENABLED: 'false',
        BOOTSY_PLANNER_AUTHORITY: authority,
        BOOTSY_PLANNER_EPOCH: epoch,
        BOOTSY_PLANNER_REQUIRE_EXPLICIT: 'true',
      };
      const args = [
        '--filter',
        '@compra-car/agents',
        'exec',
        'tsx',
        'watcher-ai-automation-cli.ts',
        '--once',
      ];
      const off = spawnSync('pnpm', args, { env, encoding: 'utf8', timeout: 30000 });
      assert.equal(off.status, 0, off.stderr);
      assert.match(off.stdout, /'?PAUSED'?/u);
      assert.match(off.stdout, /"aiCalls":0/u);
      const on = spawnSync('pnpm', args, {
        env: { ...env, WATCHER_AI_AUTOMATION_ENABLED: 'true' },
        encoding: 'utf8',
        timeout: 30000,
      });
      assert.notEqual(on.status, 0);
      assert.match(on.stderr, /WATCHER_AI_LEGACY_EXECUTION_FORBIDDEN/u);
      results.aiLegacy = { off: off.stdout.trim(), onRejected: true };
    }
    console.log(
      JSON.stringify({
        version: 'M42B2_OFFLINE_RUNTIME_PROBE_V1',
        service,
        profile,
        token,
        identity,
        results,
        network: 'DOCKER_NONE_REQUIRED_BY_RUNNER',
        providerCalls: 0,
      }),
    );
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}
main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
