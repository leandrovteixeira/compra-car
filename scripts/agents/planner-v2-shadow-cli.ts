import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
import {
  normalizePlannerV2Snapshot,
  comparePlannerV2Shadow,
  PLANNER_V2_SHADOW_SELECT,
} from '@compra-car/adapter-supabase/planner-v2-shadow';

/** Offline replay only: this CLI has no client, credentials, RPC or network transport. */
export async function runPlannerV2ShadowReceipt(
  inputPath: string,
  outputPath: string,
): Promise<void> {
  const bytes = await readFile(inputPath, 'utf8');
  const raw: unknown = JSON.parse(bytes);
  const snapshot = normalizePlannerV2Snapshot(raw);
  const report = comparePlannerV2Shadow(snapshot);
  const receipt = {
    version: 'PLANNER_V2_M1_RECEIPT_V1',
    operation: 'OFFLINE_REPLAY_OF_QA_SELECT',
    databaseMutations: 0,
    jobsCreated: 0,
    reservationsCreated: 0,
    findingsCreated: 0,
    projectId: snapshot.projectId,
    inputSha256: createHash('sha256').update(bytes).digest('hex'),
    selectSha256: createHash('sha256').update(PLANNER_V2_SHADOW_SELECT).digest('hex'),
    policyHash: snapshot.policyHash,
    report,
  };
  await writeFile(outputPath, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
  console.log(
    JSON.stringify({
      capturedAt: report.capturedAt,
      policy: report.policyVersion,
      rows: report.rows.length,
      obligations: report.rows.filter((r) => r.decision.isObligation).length,
      counts: report.counts,
    }),
  );
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const args = process.argv.slice(2);
  if (args.length !== 4 || args[0] !== '--input' || args[2] !== '--output') {
    throw new Error(
      'Usage: planner-v2-shadow-cli.ts --input QA_SELECT.json --output SHADOW_RECEIPT.json',
    );
  }
  await runPlannerV2ShadowReceipt(resolve(args[1]), resolve(args[3]));
}
