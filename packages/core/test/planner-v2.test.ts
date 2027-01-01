import { describe, expect, it } from 'vitest';
import {
  decidePlannerV2,
  planPlannerV2,
  plannerEntityKey,
  type PlannerAttempt,
  type PlannerGoal,
  type PlannerTarget,
} from '../src/agents/planner-v2';

const NOW = '2026-12-30T21:00:00Z';
it('distinguishes a verified admission from a running lease and domain satisfaction', () => {
  const t = target();
  const decision = decidePlannerV2(
    {
      ...t,
      attempts: [attempt({ status: 'QUEUED', admissionVerified: true, leaseValidUntil: null })],
    },
    NOW,
  );
  expect(decision.state).toBe('DISPATCHED');
  expect(decision.satisfaction).toBeNull();
  expect(decision.recovery[0]?.on).toBe('FACT_CHANGE');
});
it('does not consume execution attempts for a proven cancellation, while paid and UNKNOWN remain blockers', () => {
  const t = target();
  const cancelled = attempt({ admissionCancelled: true });
  expect(decidePlannerV2({ ...t, attempts: [cancelled] }, NOW).state).toBe('READY');
  for (const exposure of [{ paidSendRecorded: true }, { unknownReservation: true }]) {
    expect(
      decidePlannerV2({ ...t, attempts: [{ ...cancelled, ...exposure }] }, NOW).state,
    ).not.toBe('READY');
  }
});
it('shows durable budget recovery for an admitted but unclaimed job without admitting a duplicate', () => {
  const d = decidePlannerV2(
    {
      ...target(),
      attempts: [attempt({ status: 'QUEUED', admissionVerified: true, leaseValidUntil: null })],
      compatibilityBlockers: [
        {
          state: 'WAITING_BUDGET',
          code: 'BLOCKED_BUDGET',
          recovery: {
            on: 'BUDGET_AVAILABLE',
            notBefore: '2026-12-30T21:05:00Z',
            detail: 'Existing preflight denied capacity.',
          },
        },
      ],
    },
    NOW,
  );
  expect(d.state).toBe('WAITING_BUDGET');
  expect(d.recovery[0]?.on).toBe('BUDGET_AVAILABLE');
  expect(d.satisfaction).toBeNull();
});
function target(goal: PlannerGoal = 'PRICE_RESEARCH'): PlannerTarget {
  return {
    entity: { kind: 'MMV', id: 'commercial-version', brand: 'GWM', market: 'BR' },
    goal,
    factsRevision: 'facts-1',
    evidenceRevision: 'semantic-1',
    identity: { mm: true, mmv: true, canonicalMy: false, product: false },
    coverage: {
      state: 'MISSING',
      proofs: [],
      confirmed: 0,
      required: null,
      notApplicableBasis: null,
    },
    evidence: [],
    sourceAvailable: true,
    attempts: [],
    policy: {
      version: 701,
      enabled: true,
      maximumAttempts: 1,
      schedule: 'OPEN',
      nextWindowAt: null,
    },
    budget: 'UNKNOWN',
    budgetRetryAt: null,
    review: null,
    capabilities: [
      {
        id: 'bounded-research',
        version: 'test',
        goal,
        scopes: ['MM', 'MMV', 'PRODUCT'],
        available: true,
        requiresProduct: false,
        requiresCanonicalMy: false,
        financialClass: 'PREFLIGHT_REQUIRED',
      },
    ],
  };
}
function attempt(patch: Partial<PlannerAttempt> = {}): PlannerAttempt {
  return {
    id: 'job-1',
    evidenceRevision: 'semantic-1',
    status: 'FAILED',
    outcome: 'TIMEOUT',
    paidSendRecorded: false,
    unknownReservation: false,
    retryAt: '2026-12-30T21:01:00Z',
    leaseValidUntil: null,
    ...patch,
  };
}
function verified(t: PlannerTarget): PlannerTarget {
  return {
    ...t,
    coverage: {
      ...t.coverage,
      state: 'VERIFIED',
      proofs: [
        {
          reference: 'confirmed-domain-record',
          entityKey: plannerEntityKey(t.entity),
          goal: t.goal,
          verifier: 'existing-validator',
          factRevision: t.factsRevision,
          validFrom: null,
          validUntil: null,
        },
      ],
    },
  };
}

describe('Planner V2 M1: deterministic, non-operational obligations', () => {
  it('uses current domain-scoped contradictions without letting Spec evidence block Price', () => {
    const t = verified(target('PRICE'));
    const evidence: PlannerTarget['evidence'][number] = {
      version: 'PLANNER_EVIDENCE_V1',
      semanticRevision: 'changed',
      reference: 'official-segment',
      entityKey: plannerEntityKey(t.entity),
      goals: ['PRICE'],
      validatedFactsRevision: t.factsRevision,
      authority: 'OFFICIAL',
      snapshotDigest: 'snapshot-digest',
      verifier: 'existing-domain-verifier',
      verdict: 'CONFLICTING',
      applicableModelYears: null,
    };
    expect(decidePlannerV2({ ...t, evidence: [evidence] }, NOW).coverage.state).toBe('CONFLICTING');
    expect(decidePlannerV2({ ...t, evidence: [{ ...evidence, goals: ['SPEC'] }] }, NOW).state).toBe(
      'SATISFIED',
    );
    expect(
      decidePlannerV2({ ...t, evidence: [{ ...evidence, validatedFactsRevision: 'old' }] }, NOW)
        .state,
    ).toBe('SATISFIED');
  });
  it('converges after canonical, evidence, budget and manual changes without orphaning the goal', () => {
    const initial = target('FIPE');
    const steps = [
      { ...initial, identity: { ...initial.identity, mmv: false } },
      { ...initial, sourceAvailable: false },
      { ...initial, budget: 'DENIED' as const },
      {
        ...initial,
        review: {
          reference: 'decision',
          validatedFactsRevision: initial.factsRevision,
          executable: true,
        },
      },
      verified({ ...initial, factsRevision: 'new-fact' }),
    ];
    const results = steps.map((s) => decidePlannerV2(s, NOW));
    expect(results.map((r) => r.state)).toEqual([
      'WAITING_DEPENDENCY',
      'WAITING_EVIDENCE',
      'WAITING_BUDGET',
      'WAITING_HUMAN',
      'SATISFIED',
    ]);
    expect(new Set(results.map((r) => r.goalKey)).size).toBe(1);
    expect(results.every((r) => r.satisfaction !== null || r.recovery.length > 0)).toBe(true);
    expect(results.every((r) => !r.executionAuthorized)).toBe(true);
  });
  it.each(['GWM', 'KIA', 'BAIC', 'JEEP', 'VOLKSWAGEN'])(
    'does not couple research to FIPE, MY, Price or Spec in %s',
    (brand) => {
      for (const goal of ['FIPE', 'MY', 'PRICE_RESEARCH', 'SPEC_RESEARCH'] as const) {
        const t = { ...target(goal), entity: { ...target().entity, brand } };
        const d = decidePlannerV2(t, NOW);
        expect(d.logicalEligibility).toBe(true);
        expect(d.state).toBe('READY');
        expect(d.executionAuthorized).toBe(false);
        expect(d.persisted).toBe(false);
        expect(d.authority).toBe('V1');
      }
    },
  );
  it('allows MM research without inventing a version, MY or product', () => {
    for (const goal of ['DISCOVER_MMVS', 'PRICE_RESEARCH', 'SPEC_RESEARCH'] as const) {
      const base = target(goal);
      const d = decidePlannerV2(
        {
          ...base,
          entity: { ...base.entity, kind: 'MM' },
          identity: { mm: true, mmv: false, canonicalMy: false, product: false },
        },
        NOW,
      );
      expect(d.state).toBe('READY');
      expect(d.workRequired).toBe(true);
    }
  });
  it('can research Spec from a canonical MMV without requiring a separate MM record', () => {
    const t = target('SPEC_RESEARCH');
    expect(
      decidePlannerV2({ ...t, identity: { ...t.identity, mm: false } }, NOW).logicalEligibility,
    ).toBe(true);
    expect(() =>
      decidePlannerV2({ ...t, obligationOwner: { ...t.entity, brand: 'OTHER' } }, NOW),
    ).toThrow('INVALID_OBLIGATION_SCOPE');
  });
  it('keeps source opportunities as investigation, never canonical identity proof', () => {
    const t = target('RESOLVE_IDENTITY');
    const d = decidePlannerV2(
      {
        ...t,
        entity: { ...t.entity, kind: 'SOURCE_OPPORTUNITY' },
        identity: { mm: false, mmv: false, canonicalMy: false, product: false },
      },
      NOW,
    );
    expect(d.workRequired).toBe(true);
    expect(d.satisfaction).toBeNull();
    expect(d.state).toBe('WAITING_CAPABILITY');
  });
  it('distinguishes logical research from an executor requiring product/MY', () => {
    const t = target();
    const d = decidePlannerV2(
      {
        ...t,
        capabilities: t.capabilities.map((c) => ({
          ...c,
          requiresProduct: true,
          requiresCanonicalMy: true,
        })),
      },
      NOW,
    );
    expect(d.logicalEligibility).toBe(true);
    expect(d.state).toBe('WAITING_CAPABILITY');
    expect(d.recovery[0].on).toBe('CAPABILITY_CHANGE');
  });
  it('never enables price application with only a known product', () => {
    const t = target('PRICE');
    const d = decidePlannerV2(
      {
        ...t,
        entity: { ...t.entity, kind: 'PRODUCT' },
        identity: { ...t.identity, product: true },
      },
      NOW,
    );
    expect(d.logicalEligibility).toBe(false);
    expect(d.state).toBe('WAITING_DEPENDENCY');
  });
  it('does not treat completed, partial or negative runs as satisfaction', () => {
    for (const outcome of ['APPLIED', 'PARTIAL', 'INSUFFICIENT_EVIDENCE', 'UNKNOWN'] as const) {
      const d = decidePlannerV2(
        { ...target(), attempts: [attempt({ status: 'COMPLETED', outcome })] },
        NOW,
      );
      expect(d.workRequired).toBe(true);
      expect(d.satisfaction).toBeNull();
    }
  });
  it('expires proof at the commercial boundary while retaining the old reference in input', () => {
    const t = verified(target('PRICE'));
    const expired = {
      ...t,
      coverage: {
        ...t.coverage,
        proofs: t.coverage.proofs.map((p) => ({ ...p, validUntil: NOW })),
      },
    };
    expect(decidePlannerV2(expired, NOW).coverage.state).toBe('STALE');
    expect(decidePlannerV2(expired, NOW).workRequired).toBe(true);
    expect(expired.coverage.proofs).toHaveLength(1);
  });
  it('requires positive proof, current fact revision and correct scope to satisfy', () => {
    const t = verified(target('FIPE'));
    expect(decidePlannerV2(t, NOW).state).toBe('SATISFIED');
    for (const patch of [
      { proofs: [] },
      { proofs: t.coverage.proofs.map((p) => ({ ...p, entityKey: 'another-trim' })) },
      { proofs: t.coverage.proofs.map((p) => ({ ...p, factRevision: 'old' })) },
    ]) {
      expect(decidePlannerV2({ ...t, coverage: { ...t.coverage, ...patch } }, NOW).state).not.toBe(
        'SATISFIED',
      );
    }
    expect(
      decidePlannerV2(
        { ...target(), coverage: { ...target().coverage, state: 'NOT_APPLICABLE' } },
        NOW,
      ).satisfaction,
    ).toBeNull();
  });
  it('keeps confirmed Spec partial when the required denominator is unknown', () => {
    const t = verified(target('SPEC'));
    const d = decidePlannerV2(
      { ...t, coverage: { ...t.coverage, confirmed: 40, required: null } },
      NOW,
    );
    expect(d.coverage.state).toBe('PARTIAL');
    expect(d.workRequired).toBe(true);
    expect(d.satisfaction).toBeNull();
    expect(
      decidePlannerV2({ ...t, coverage: { ...t.coverage, confirmed: 40, required: 40 } }, NOW)
        .state,
    ).toBe('SATISFIED');
  });
  it('does not extend the existing one-attempt limit or reset paid scope after policy changes', () => {
    const t = { ...target(), attempts: [attempt()] };
    expect(decidePlannerV2(t, NOW).blockers.some((b) => b.code === 'ATTEMPTS_EXHAUSTED')).toBe(
      true,
    );
    const changed = { ...t, policy: { ...t.policy, version: 702 } };
    expect(decidePlannerV2(changed, NOW).workKey).toBe(decidePlannerV2(t, NOW).workKey);
    const paid = decidePlannerV2(
      { ...target(), attempts: [attempt({ status: 'COMPLETED', paidSendRecorded: true })] },
      NOW,
    );
    expect(paid.blockers.some((b) => b.code === 'UNCHANGED_PAID_EVIDENCE')).toBe(true);
  });
  it('keeps UNKNOWN reconciliation even with new evidence; manual facts do not erase exposure', () => {
    const t = {
      ...target(),
      evidenceRevision: 'new',
      attempts: [attempt({ unknownReservation: true })],
    };
    expect(decidePlannerV2(t, NOW).state).toBe('RECONCILIATION_REQUIRED');
    const d = decidePlannerV2(verified(t), NOW);
    expect(d.state).toBe('SATISFIED');
    expect(d.financialReconciliationRequired).toBe(true);
    expect(d.attemptIds).toEqual(['job-1']);
  });
  it('combines backoff with schedule without upgrading a retry into admission', () => {
    const t = {
      ...target(),
      policy: {
        ...target().policy,
        maximumAttempts: 2,
        schedule: 'CLOSED' as const,
        nextWindowAt: '2026-12-31T03:00:00Z',
      },
      attempts: [attempt()],
    };
    const d = decidePlannerV2(t, NOW);
    expect(d.state).toBe('RETRY_WAIT');
    expect(d.blockers.map((b) => b.code)).toContain('OUTSIDE_WINDOW');
    expect(d.executionAuthorized).toBe(false);
  });
  it('never treats an unverified brand job or stale lease as exact in-progress execution', () => {
    const t = { ...target(), attempts: [attempt({ status: 'RUNNING', leaseValidUntil: null })] };
    expect(decidePlannerV2(t, NOW).state).not.toBe('RUNNING');
    expect(
      decidePlannerV2(
        {
          ...t,
          attempts: [attempt({ status: 'RUNNING', leaseValidUntil: '2026-12-30T22:00:00Z' })],
        },
        NOW,
      ).state,
    ).toBe('RUNNING');
  });
  it('requires a live action verdict for the same facts; a rejection does not close coverage', () => {
    const t = {
      ...target(),
      review: { reference: 'review-1', executable: true, validatedFactsRevision: 'facts-1' },
    };
    expect(decidePlannerV2(t, NOW).state).toBe('WAITING_HUMAN');
    expect(decidePlannerV2({ ...t, factsRevision: 'changed' }, NOW).actionability).toBe('NONE');
    expect(
      decidePlannerV2({ ...t, review: { ...t.review, executable: false } }, NOW).workRequired,
    ).toBe(true);
  });
  it('records legitimate budget/source/contradiction blockers with recovery', () => {
    const t = target();
    expect(decidePlannerV2({ ...t, budget: 'DENIED' }, NOW).state).toBe('WAITING_BUDGET');
    expect(decidePlannerV2({ ...t, sourceAvailable: false }, NOW).state).toBe('WAITING_EVIDENCE');
    const d = decidePlannerV2({ ...t, coverage: { ...t.coverage, state: 'CONFLICTING' } }, NOW);
    expect(d.recovery.every((r) => r.detail.length > 0)).toBe(true);
  });
  it('keeps one research obligation across products/MYs, with separate MY applicability goals', () => {
    const t = target();
    const p26 = {
      ...t,
      entity: { ...t.entity, kind: 'PRODUCT' as const, id: '2026' },
      obligationOwner: t.entity,
    };
    const p27 = { ...p26, entity: { ...p26.entity, id: '2027' } };
    const decisions = planPlannerV2([t, p26, p27, t], NOW);
    expect(decisions.filter((d) => d.isObligation)).toHaveLength(1);
    expect(new Set(decisions.map((d) => d.goalKey)).size).toBe(1);
    expect(decisions).toHaveLength(3);
    expect(() => planPlannerV2([p26], NOW)).toThrow('ORPHAN_PROJECTION');
  });
  it('is deterministic under input reordering, rejects conflicts and has no orphan outcomes', () => {
    const inputs = ['FIPE', 'MY', 'PRICE_RESEARCH', 'SPEC_RESEARCH'].map((g) =>
      target(g as PlannerGoal),
    );
    const a = planPlannerV2(inputs, NOW),
      b = planPlannerV2([...inputs].reverse(), NOW);
    expect(a).toEqual(b);
    expect(planPlannerV2(inputs, NOW)).toEqual(a);
    expect(inputs.every((t) => t.attempts.length === 0)).toBe(true);
    expect(a.every((d) => !d.workRequired || d.recovery.length > 0)).toBe(true);
    expect(() =>
      planPlannerV2([target(), { ...target(), factsRevision: 'conflict' }], NOW),
    ).toThrow('CONFLICTING_GOAL_INPUT');
  });
});
