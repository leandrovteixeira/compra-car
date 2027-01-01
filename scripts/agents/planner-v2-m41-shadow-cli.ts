import { readFile, writeFile } from 'node:fs/promises';
import { planPlannerV2 } from '@compra-car/core/planner-v2';
import {
  normalizePlannerV2M41,
  PLANNER_V2_M41_SELECT,
} from '../../packages/adapter-supabase/src/planner-v2-m41-compatibility';
import { normalizePlannerV2M2 } from '../../packages/adapter-supabase/src/planner-v2-m2-compatibility';
const args = process.argv.slice(2);
if (args.length === 1 && args[0] === '--sql') {
  console.log(JSON.stringify(PLANNER_V2_M41_SELECT));
} else {
  if (args.length !== 4 || args[0] !== '--input' || args[2] !== '--output')
    throw Error('Usage: --sql | --input SNAPSHOT --output REPORT');
  const raw = JSON.parse(await readFile(args[1]!, 'utf8'));
  const before = normalizePlannerV2M2(raw),
    after = normalizePlannerV2M41(raw);
  const a = planPlannerV2(before.snapshot.targets, before.snapshot.capturedAt),
    b = planPlannerV2(after.snapshot.targets, after.snapshot.capturedAt);
  const counts = (rows: typeof a) =>
    Object.fromEntries(
      [...new Set(rows.map((r) => r.state))]
        .sort()
        .map((s) => [s, rows.filter((r) => r.state === s).length]),
    );
  const gaps = a.filter((d) => d.state === 'WAITING_CAPABILITY');
  const matrix = gaps.map((d) => ({
    entity: d.entity,
    goal: d.goal,
    projectionKey: d.projectionKey,
    before: d.state,
    beforeCodes: d.blockers.map((x) => x.code),
    after: b.find((x) => x.projectionKey === d.projectionKey)?.state,
    afterCodes: b.find((x) => x.projectionKey === d.projectionKey)?.blockers.map((x) => x.code),
  }));
  const receipt = {
    version: 'PLANNER_V2_M41_SHADOW_V1',
    authority: 'V1',
    executionAuthorized: false,
    capturedAt: after.snapshot.capturedAt,
    before: counts(a),
    after: counts(b),
    m41: after.m41,
    matrix,
    rows: b,
  };
  await writeFile(args[3]!, JSON.stringify(receipt, null, 2) + '\n');
  console.log(
    JSON.stringify({
      before: receipt.before,
      after: receipt.after,
      matrix: matrix.length,
      researchReady: after.m41.researchReady,
    }),
  );
}
