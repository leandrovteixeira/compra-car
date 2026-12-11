import { readFile } from 'node:fs/promises';

import { planBrandWork, type PlannerSnapshot } from './agent-work-plan';

async function main() {
  const [snapshotPath, ...extra] = process.argv.slice(2);
  if (!snapshotPath || extra.length) {
    throw new Error('Uso: pnpm --filter @compra-car/agents plan:shadow <snapshot.json>');
  }

  // The handoff exporter supplies canonical evidence and existing Agent Jobs.
  // No database client, dispatcher or provider is loaded by this command.
  const snapshot = JSON.parse(
    (await readFile(snapshotPath, 'utf8')).replace(/^\uFEFF/u, ''),
  ) as PlannerSnapshot;
  process.stdout.write(JSON.stringify(planBrandWork(snapshot), null, 2) + '\n');
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : 'PLANNER_FAILED');
  process.exitCode = 1;
});
