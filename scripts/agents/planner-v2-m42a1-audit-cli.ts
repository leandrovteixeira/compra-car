import { readFile, writeFile } from 'node:fs/promises';
import { planPlannerV2 } from '@compra-car/core/planner-v2';
import { normalizePlannerV2M41 } from '../../packages/adapter-supabase/src/planner-v2-m41-compatibility';
import { normalizePlannerV2M42A1 } from '../../packages/adapter-supabase/src/planner-v2-m42a1-compatibility';
import { preparePlannerM3Frame } from '../../packages/adapter-supabase/src/planner-v2-m3-ledger';

const [input, output] = process.argv.slice(2);
if (!input || !output) throw Error('Usage: SNAPSHOT OUTPUT');
const raw = JSON.parse(await readFile(input, 'utf8'));
const previous = normalizePlannerV2M41(raw);
const current = normalizePlannerV2M42A1(raw);
const before = planPlannerV2(previous.snapshot.targets, previous.snapshot.capturedAt);
const after = planPlannerV2(current.snapshot.targets, current.snapshot.capturedAt);
const frame = preparePlannerM3Frame(raw);
const counts = (rows: typeof after) =>
  Object.fromEntries(
    [...new Set(rows.map((r) => r.state))]
      .sort()
      .map((s) => [s, rows.filter((r) => r.state === s).length]),
  );
const receipt = {
  version: 'PLANNER_V2_M42A1_AUDIT_V1',
  capturedAt: current.snapshot.capturedAt,
  authority: 'V1',
  epoch: 1,
  executionAuthorized: false,
  before: counts(before),
  after: counts(after),
  frame: frame.summary,
  brands: [...new Set(after.map((d) => d.entity.brand))].sort().map((brand) => ({
    brand,
    projections: after.filter((d) => d.entity.brand === brand).length,
    owners: after.filter((d) => d.entity.brand === brand && d.isObligation).length,
    states: counts(after.filter((d) => d.entity.brand === brand)),
  })),
  missingRecovery: after
    .filter((d) => d.state !== 'READY' && d.state !== 'SATISFIED' && d.recovery.length === 0)
    .map((d) => d.projectionKey),
  contracts: raw.m42a1.contracts,
  decisions: after,
};
await writeFile(output, JSON.stringify(receipt, null, 2) + '\n');
console.log(
  JSON.stringify({
    before: receipt.before,
    after: receipt.after,
    frame: receipt.frame,
    missingRecovery: receipt.missingRecovery.length,
  }),
);
