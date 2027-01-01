import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  normalizePlannerV2M2,
  normalizePlannerV2Snapshot,
  comparePlannerV2Shadow,
  createPlannerV2EventAdapter,
  consumePlannerV2Shadow,
} from '@compra-car/adapter-supabase/planner-v2-shadow';
type PlannerShadowRow = ReturnType<typeof comparePlannerV2Shadow>['rows'][number];

/** Offline paired replay and ACK preparation. Does not connect to QA or send prepared ACKs. */
export async function replayPlannerV2M2(inputPath: string, eventPath: string, outputPath: string) {
  const raw: unknown = JSON.parse(await readFile(inputPath, 'utf8'));
  const envelope = raw as { snapshot: unknown };
  const compatible = normalizePlannerV2M2(raw);
  const before = comparePlannerV2Shadow(normalizePlannerV2Snapshot(envelope.snapshot));
  const after = comparePlannerV2Shadow(compatible.snapshot);
  const rows = new Map(after.rows.map((r) => [r.decision.projectionKey, r]));
  function classify(old: PlannerShadowRow) {
    const now = rows.get(old.decision.projectionKey);
    if (!now)
      return {
        key: old.decision.projectionKey,
        kind: 'SCOPE_REMOVED',
        before: old.decision.state,
        after: null,
      };
    const missing = now.decision.blockers.map((b) => b.code);
    const kind =
      now.decision.state !== 'WAITING_CAPABILITY'
        ? 'ADAPTER_M1_LIMITATION_RESOLVED'
        : missing.includes('EVIDENCE_SCOPE_MAPPING_REQUIRED') ||
            missing.includes('LIVE_EXECUTION_READ_REQUIRED')
          ? 'LEGACY_COMPATIBILITY_CONTRACT_MISSING'
          : missing.includes('EXECUTOR_SCOPE_UNSUPPORTED')
            ? 'EXECUTOR_SCOPE_MISSING'
            : 'READ_CONTRACT_OR_SCOPE_MISSING';
    return {
      key: old.decision.projectionKey,
      kind,
      before: old.decision.state,
      after: now.decision.state,
      blockers: missing,
    };
  }
  const waiting = before.rows
    .filter((r) => r.decision.state === 'WAITING_CAPABILITY')
    .map(classify);
  const events: unknown = JSON.parse(await readFile(eventPath, 'utf8'));
  const prepared: { name: string; args: Readonly<Record<string, unknown>> }[] = [];
  const port = createPlannerV2EventAdapter({
    projectId: 'shfsjyjxmgwnlexmdkcs',
    select: async () => raw,
    rpc: async (name, args) => {
      if (name === 'qa_planner_v2_pending') return events;
      prepared.push({ name, args });
      return { status: 'PREPARED_ONLY' };
    },
  });
  const receipts = await consumePlannerV2Shadow(port, 's28-m2-qa', 100);
  const counts: Record<string, number> = {};
  for (const row of waiting) counts[row.kind] = (counts[row.kind] ?? 0) + 1;
  const report = {
    version: 'PLANNER_V2_M2_REPLAY_V1',
    mode: 'SHADOW',
    authority: 'V1',
    executionAuthorized: false,
    capturedAt: compatible.snapshot.capturedAt,
    policyVersion: compatible.snapshot.policyVersion,
    beforeCounts: before.counts,
    afterCounts: after.counts,
    waitingCapabilityBefore: waiting.length,
    waitingCapabilityAfter: after.rows.filter((r) => r.decision.state === 'WAITING_CAPABILITY')
      .length,
    classifications: counts,
    waitingCapabilityMatrix: waiting,
    scopeCapabilities: compatible.classifications,
    receiptStatus: 'PREPARED_ONLY_NOT_SENT',
    receipts,
    preparedAcknowledgements: prepared,
    after,
  };
  await writeFile(outputPath, JSON.stringify(report, null, 2) + '\n');
  console.log(
    JSON.stringify({
      capturedAt: report.capturedAt,
      before: report.waitingCapabilityBefore,
      after: report.waitingCapabilityAfter,
      counts,
      events: receipts.length,
    }),
  );
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const a = process.argv.slice(2);
  if (a.length !== 6 || a[0] !== '--input' || a[2] !== '--events' || a[4] !== '--output')
    throw Error('Usage: --input SNAPSHOT --events EVENTS --output REPORT');
  await replayPlannerV2M2(resolve(a[1]), resolve(a[3]), resolve(a[5]));
}
