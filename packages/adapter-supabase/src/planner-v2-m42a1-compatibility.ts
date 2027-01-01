import {
  decidePlannerV2,
  plannerEntityKey,
  type PlannerEvidenceEnvelope,
  type PlannerTarget,
} from '@compra-car/core/planner-v2';
import { normalizePlannerV2M41 } from './planner-v2-m41-compatibility';
import {
  reconcilePlannerExecutionState,
  reconcilePlannerAdmissionState,
} from './planner-v2-execution-state';
import { reconcilePlannerManualState } from './planner-v2-manual-state';
import { reconcilePlannerWatcherState } from './planner-v2-watcher-state';

type Row = Record<string, unknown>;
function row(value: unknown): Row {
  if (!value || typeof value !== 'object' || Array.isArray(value))
    throw Error('M42A1_READ_CONTRACT_INVALID');
  return value as Row;
}

/** Investigation provenance never supplies domain coverage or publication permission. */
export function normalizePlannerV2M42A1(input: unknown) {
  const m = row(row(input).m42a1);
  if (m.version !== 'PLANNER_V2_M42A1_READ_V1' || !Array.isArray(m.executionEvidence))
    throw Error('M42A1_READ_CONTRACT_INVALID');
  const contracts = row(m.contracts);
  const evidence = m.executionEvidence.map(row);
  const compatible = normalizePlannerV2M41(input);
  const now = Date.parse(compatible.snapshot.capturedAt);
  const manualTargets = reconcilePlannerManualState(
    compatible.snapshot.targets,
    row(input).m44facts,
    compatible.context,
  );
  const watcherTargets = reconcilePlannerWatcherState(manualTargets, row(input).m44watcher);
  const targets = watcherTargets.map((t): PlannerTarget => {
    const decision = decidePlannerV2(t, compatible.snapshot.capturedAt);
    if (!decision.capability || decision.financialClass !== 'PREFLIGHT_REQUIRED') return t;
    // The dedicated secondary-source verifier above does not satisfy official application contracts.
    if (decision.capability === 'existing-watcher@WATCHER_FLIGHT_V1') return t;
    const key = JSON.stringify([plannerEntityKey(t.entity), t.goal]);
    const e = evidence.find((v) => v.goal_key === key && v.facts_revision === t.factsRevision);
    const proof = e?.proof ? row(e.proof) : null;
    const valid =
      contracts[decision.capability] &&
      e?.state === 'REQUEST_READY' &&
      typeof e.evidence_revision === 'string' &&
      proof?.version === 'PLANNER_EVIDENCE_V1' &&
      proof.semanticRevision === e.evidence_revision &&
      proof.entityKey === plannerEntityKey(t.entity) &&
      proof.validatedFactsRevision === t.factsRevision &&
      proof.purpose === 'INVESTIGATION_NOT_APPLICATION' &&
      proof.applicationAuthorized === false &&
      proof.authority === 'OFFICIAL' &&
      proof.verdict === 'VERIFIED' &&
      proof.verifier === 'BOUNDED_OFFICIAL_INVESTIGATION_V1' &&
      typeof proof.snapshotDigest === 'string' &&
      /^[a-f0-9]{64}$/.test(proof.snapshotDigest) &&
      Array.isArray(proof.goals) &&
      proof.goals.includes(t.goal) &&
      Date.parse(String(proof.validFrom)) <= now &&
      Date.parse(String(proof.validUntil)) > now;
    if (!valid)
      return {
        ...t,
        compatibilityBlockers: [
          ...(t.compatibilityBlockers ?? []),
          {
            state: 'WAITING_EVIDENCE',
            code: 'EXECUTION_SOURCE_EVIDENCE_REQUIRED',
            recovery: {
              on: 'NEW_EVIDENCE',
              notBefore: null,
              detail:
                typeof e?.reason === 'string'
                  ? e.reason
                  : 'Bounded official request inspection pending; automatic reassessment.',
            },
          },
        ],
      };
    return {
      ...t,
      evidenceRevision: String(e.evidence_revision),
      sourceAvailable: true,
      evidence: [...t.evidence, proof as unknown as PlannerEvidenceEnvelope],
    };
  });
  const execution = row(input).m43;
  const reconciled =
    execution === undefined
      ? targets
      : reconcilePlannerExecutionState(targets, execution, row(row(row(input).m41).authority));
  const admitted =
    row(input).m44 === undefined
      ? reconciled
      : reconcilePlannerAdmissionState(
          reconciled,
          row(input).m44,
          row(row(row(input).m41).authority),
          compatible.snapshot.capturedAt,
        );
  return { ...compatible, snapshot: { ...compatible.snapshot, targets: admitted } };
}
