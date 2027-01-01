import { readFile, writeFile } from 'node:fs/promises';
import { plannerEntityKey, type PlannerDecision } from '@compra-car/core/planner-v2';

const args = process.argv.slice(2);
if (args.length !== 6 || args[0] !== '--ledger' || args[2] !== '--shadow' || args[4] !== '--output')
  throw Error('Usage: --ledger RECEIPT --shadow FRESH_SHADOW --output REPORT');
interface LedgerRow {
  id: string;
  revision: number;
  entity: PlannerDecision['entity'];
  goal: string;
  state: string;
  workKey: string;
  capability: string | null;
  snapshotAt: string;
  v1Attempts: { id: string; status: string; admissionCached: unknown; retryAt: string | null }[];
}
const ledger = JSON.parse(await readFile(args[1]!, 'utf8')) as {
  capturedAt: string;
  pendingFactEvents: number;
  obligations: LedgerRow[];
};
const shadow = JSON.parse(await readFile(args[3]!, 'utf8')) as {
  capturedAt: string;
  rows: PlannerDecision[];
};
const key = (entity: PlannerDecision['entity'], goal: string) =>
  JSON.stringify([plannerEntityKey(entity), goal]);
const latest = new Map(
  shadow.rows.filter((d) => d.isObligation).map((d) => [key(d.entity, d.goal), d]),
);
const matrix = ledger.obligations.map((o) => {
  const fresh = latest.get(key(o.entity, o.goal));
  return {
    obligationId: o.id,
    revision: o.revision,
    entity: o.entity,
    goal: o.goal,
    persistedState: o.state,
    persistedSnapshotAt: o.snapshotAt,
    latestReadOnlyState: fresh?.state ?? null,
    divergence: fresh
      ? fresh.state === o.state
        ? 'SAME_STATE'
        : 'LEDGER_FRAME_RECONCILIATION_DUE'
      : 'RECOVERY_OR_OUTSIDE_CURRENT_UNIVERSE',
    capability: fresh?.capability ?? o.capability,
    factoryContract:
      fresh?.financialClass === 'ZERO_PROVIDER' && fresh.capability === 'ENTITY_SOURCE_RESEARCH@V1'
        ? 'BOUNDED_RESEARCH_KERNEL_CERTIFIED_IN_ISOLATION'
        : 'EXECUTION_CONTRACT_NOT_CERTIFIED_OR_NOT_REQUIRED',
    v1ExactScopeAttempts: o.v1Attempts,
    operationalAdmission: 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN',
    recovery: fresh?.recovery ?? null,
    adoptionAuthorized: false,
  };
});
const byBrand = [...new Set(matrix.map((r) => r.entity.brand))].sort().map((brand) => {
  const rows = matrix.filter((r) => r.entity.brand === brand);
  return {
    brand,
    obligations: rows.length,
    changedState: rows.filter((r) => r.divergence === 'LEDGER_FRAME_RECONCILIATION_DUE').length,
    v1ScopeAttempts: rows.reduce((n, r) => n + r.v1ExactScopeAttempts.length, 0),
    preparedResearch: rows.filter(
      (r) => r.factoryContract === 'BOUNDED_RESEARCH_KERNEL_CERTIFIED_IN_ISOLATION',
    ).length,
  };
});
const receipt = {
  version: 'PLANNER_V2_M42A_COMPARISON_V1',
  readOnly: true,
  authority: 'V1',
  epoch: 1,
  executionAuthorized: false,
  ledgerCapturedAt: ledger.capturedAt,
  freshCapturedAt: shadow.capturedAt,
  pendingFactEventsAtLedgerRead: ledger.pendingFactEvents,
  canonicalProjections: shadow.rows.length,
  canonicalOwners: latest.size,
  persistedObligations: matrix.length,
  byBrand,
  matrix,
  limits: [
    'V1 cached admission is not a live admission or an exact lease certificate.',
    'Fresh offline decisions do not update or authorize the persisted ledger.',
    'UNMAPPED evidence never authorizes a new paid request.',
  ],
};
await writeFile(args[5]!, JSON.stringify(receipt, null, 2) + '\n');
console.log(
  JSON.stringify({
    byBrand,
    projections: receipt.canonicalProjections,
    owners: receipt.canonicalOwners,
    obligations: matrix.length,
    divergences: matrix.filter((r) => r.divergence === 'LEDGER_FRAME_RECONCILIATION_DUE').length,
  }),
);
