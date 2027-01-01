import {
  decidePlannerV2,
  plannerEntityKey,
  type PlannerEvidenceEnvelope,
  type PlannerTarget,
  type PlannerCapability,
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

/** One investigation verifier for both selection and admission projection. Never application proof. */
function verifiedInvestigation(
  t: PlannerTarget,
  e: Row | undefined,
  now: number,
  capability?: string,
) {
  const p = e?.proof ? row(e.proof) : null;
  return e?.state === 'REQUEST_READY' &&
    typeof e.evidence_revision === 'string' &&
    p?.version === 'PLANNER_EVIDENCE_V1' &&
    p.semanticRevision === e.evidence_revision &&
    p.entityKey === plannerEntityKey(t.entity) &&
    p.validatedFactsRevision === t.factsRevision &&
    p.purpose === 'INVESTIGATION_NOT_APPLICATION' &&
    p.applicationAuthorized === false &&
    p.authority === 'OFFICIAL' &&
    p.verdict === 'VERIFIED' &&
    p.verifier === 'BOUNDED_OFFICIAL_INVESTIGATION_V1' &&
    typeof p.snapshotDigest === 'string' &&
    /^[a-f0-9]{64}$/u.test(p.snapshotDigest) &&
    Array.isArray(p.goals) &&
    p.goals.includes(t.goal) &&
    Date.parse(String(p.validFrom)) <= now &&
    Date.parse(String(p.validUntil)) > now &&
    (p.capability === undefined || p.capability === capability)
    ? p
    : null;
}

function nativeInvestigationTarget(
  t: PlannerTarget,
  contracts: Row,
  e: Row | undefined,
  now: number,
): PlannerTarget {
  const capabilities = t.capabilities.map((c): PlannerCapability => {
    const value = contracts[c.id + '@' + c.version];
    if (!value) return c;
    const r = row(value);
    if (r.version !== 'PLANNER_EXECUTION_CONTRACT_V1' || r.executor !== 'WORKER') return c;
    const financial =
      r.financial_class === 'BY_GOAL'
        ? t.goal === 'SPEC_RESEARCH'
          ? 'ZERO_PROVIDER'
          : 'PREFLIGHT_REQUIRED'
        : r.financial_class;
    return financial === 'ZERO_PROVIDER' || financial === 'PREFLIGHT_REQUIRED'
      ? {
          ...c,
          financialClass: financial,
          // M2 proved one exact existing product/MY for this canonical owner. SQL rechecks it.
          scopes:
            t.entity.kind === 'MMV' &&
            t.identity.product &&
            t.identity.canonicalMy &&
            ['existing-price', 'existing-spec'].includes(c.id) &&
            t.capabilities.some((b) => b.id === 'EXISTING_CANONICAL_PRODUCT_BRIDGE' && b.available)
              ? [...new Set([...c.scopes, 'MMV' as const])]
              : c.scopes,
        }
      : c;
  });
  if (!['PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(t.goal)) return { ...t, capabilities };
  const natives = capabilities.filter(
    (c) =>
      c.id !== 'ENTITY_SOURCE_RESEARCH' &&
      c.available &&
      c.scopes.includes(t.entity.kind) &&
      (!c.requiresProduct || t.identity.product) &&
      (!c.requiresCanonicalMy || t.identity.canonicalMy) &&
      ['existing-price', 'existing-spec', 'EXISTING_CANONICAL_PRODUCT_BRIDGE'].includes(c.id),
  );
  const native =
    natives.find((c) => {
      const key = c.id + '@' + c.version,
        proof = verifiedInvestigation(t, e, now, key);
      return (
        proof?.capability === key &&
        typeof e?.candidate_hash === 'string' &&
        /^[a-f0-9]{64}$/u.test(e.candidate_hash) &&
        proof.reference === 'official-request:' + e.candidate_hash
      );
    }) ??
    natives.find((c) => c.financialClass === 'ZERO_PROVIDER') ??
    natives[0];
  if (!native) return { ...t, capabilities };
  const key = native.id + '@' + native.version,
    r = contracts[key] ? row(contracts[key]) : null;
  const proof = verifiedInvestigation(t, e, now, key);
  const ready =
    r?.version === 'PLANNER_EXECUTION_CONTRACT_V1' &&
    r.executor === 'WORKER' &&
    (native.financialClass === 'ZERO_PROVIDER' ||
      (proof?.capability === key &&
        typeof e?.candidate_hash === 'string' &&
        /^[a-f0-9]{64}$/u.test(e.candidate_hash) &&
        proof.reference === 'official-request:' + e.candidate_hash));
  // The deterministic source investigator stays eligible until an exact native request is verified.
  // A canonical zero-provider bridge can also bind the already existing product without AI.
  return {
    ...t,
    capabilities: ready
      ? capabilities.map((c) =>
          c.id === 'ENTITY_SOURCE_RESEARCH' || (natives.includes(c) && c !== native)
            ? { ...c, available: false }
            : c,
        )
      : capabilities,
  };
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
  const targets = watcherTargets.map((original): PlannerTarget => {
    const key = JSON.stringify([plannerEntityKey(original.entity), original.goal]);
    const e = evidence.find(
      (v) => v.goal_key === key && v.facts_revision === original.factsRevision,
    );
    if (original.goal === 'FIPE' && original.entity.kind === 'MMV') {
      const p = e?.proof ? row(e.proof) : null;
      const ready =
        e?.state === 'REQUEST_READY' &&
        p?.version === 'PLANNER_EVIDENCE_V1' &&
        p.verifier === 'CURRENT_CANONICAL_FIPE_CONTEXT_V1' &&
        p.authority === 'UNKNOWN' &&
        p.verdict === 'UNVERIFIED' &&
        p.applicationAuthorized === false &&
        p.purpose === 'INVESTIGATION_NOT_APPLICATION' &&
        p.capability === 'existing-fipe@V1' &&
        p.maximumProviderCalls === 0 &&
        p.maximumUsd === 0 &&
        p.snapshotDigest === null &&
        typeof p.requestEvidenceVersion === 'string' &&
        /^[a-f0-9]{32}$/u.test(p.requestEvidenceVersion) &&
        p.entityKey === plannerEntityKey(original.entity) &&
        p.validatedFactsRevision === original.factsRevision &&
        Array.isArray(p.goals) &&
        p.goals.includes('FIPE') &&
        typeof e.candidate_hash === 'string' &&
        /^[a-f0-9]{64}$/u.test(e.candidate_hash) &&
        e.evidence_revision === 'FIPE_CONTEXT:' + e.candidate_hash &&
        p.semanticRevision === e.evidence_revision &&
        p.reference === 'canonical-fipe-context:' + e.candidate_hash;
      if (ready) return { ...original, evidenceRevision: String(e!.evidence_revision) };
      return {
        ...original,
        compatibilityBlockers: [
          ...(original.compatibilityBlockers ?? []),
          {
            state: 'WAITING_EVIDENCE',
            code: 'FIPE_CANONICAL_CONTEXT_PENDING',
            recovery: {
              on: 'FACT_CHANGE',
              notBefore: null,
              detail:
                typeof e?.reason === 'string'
                  ? e.reason
                  : 'Inspect the current canonical discovery context; no official application is inferred.',
            },
          },
        ],
      };
    }
    const t = nativeInvestigationTarget(original, contracts, e, now);
    const decision = decidePlannerV2(t, compatible.snapshot.capturedAt);
    if (!decision.capability || decision.financialClass !== 'PREFLIGHT_REQUIRED') return t;
    // The dedicated secondary-source verifier above does not satisfy official application contracts.
    if (decision.capability === 'existing-watcher@WATCHER_FLIGHT_V1') return t;
    const proof = verifiedInvestigation(t, e, now, decision.capability);
    if (!contracts[decision.capability] || !proof)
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
      evidenceRevision: String(e!.evidence_revision),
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
