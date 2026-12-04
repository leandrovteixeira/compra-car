import { randomUUID } from 'node:crypto';
import { writeFile } from 'node:fs/promises';
import { jeepApproved, jeepSource, runBrowserWorker } from './browser-worker';

async function main() {
  const [output] = process.argv.slice(2);
  if (!output) throw new Error('Output JSON path required');
  const controller = new AbortController();
  process.once('SIGINT', () => controller.abort());
  const result = await runBrowserWorker(jeepSource, {
    id: randomUUID(),
    approved: jeepApproved(process.env.BROWSER_WORKER_JEEP_APPROVED === 'true'),
    signal: controller.signal,
    headed: process.env.BROWSER_WORKER_HEADED === 'true',
    executablePath: process.env.BROWSER_WORKER_CHROME_PATH,
    limits: {
      durationMs: 120000,
      stepMs: 12000,
      requests: 300,
      navigations: 1,
      maxEvidence: 1000,
      rssBytes: 256 * 1024 * 1024,
    },
  });
  await writeFile(output, JSON.stringify(result, null, 2) + '\n', { flag: 'wx' });
  console.log(
    JSON.stringify({
      state: result.state,
      reason: result.reason,
      discovered: result.discovered,
      processed: result.processed,
      issues: result.issues,
      output,
    }),
  );
  if (!result.batch.captures.length) process.exitCode = 2;
}

void main().catch(() => {
  console.error('BROWSER_WORKER_CLI_FAILED');
  process.exitCode = 1;
});
