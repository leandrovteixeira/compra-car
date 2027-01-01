import { describe, expect, it, vi } from 'vitest';
import { decidePlannerV2, plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
import { normalizePlannerV2M42A1 } from '../src/planner-v2-m42a1-compatibility';
vi.mock('../src/planner-v2-m41-compatibility', () => ({
  normalizePlannerV2M41: (input: unknown) => input,
}));
const target: PlannerTarget = {
  entity: { kind: 'MMV', id: 'canonical', brand: 'GWM', market: 'BR' },
  goal: 'MY',
  factsRevision: 'facts',
  evidenceRevision: 'UNMAPPED',
  identity: { mm: true, mmv: true, product: false, canonicalMy: false },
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
  review: null,
  policy: {
    version: 701,
    enabled: true,
    maximumAttempts: 4,
    schedule: 'OPEN',
    nextWindowAt: null,
  },
  budget: 'UNKNOWN',
  budgetRetryAt: null,
  capabilities: [
    {
      id: 'existing-my',
      version: 'V1',
      goal: 'MY',
      scopes: ['MMV'],
      available: true,
      requiresProduct: false,
      requiresCanonicalMy: false,
      financialClass: 'PREFLIGHT_REQUIRED',
    },
  ],
};
const at = '2026-12-31T23:00:00Z';
function input(proof?: Record<string, unknown>) {
  return {
    snapshot: { capturedAt: at, targets: [structuredClone(target)] },
    m42a1: {
      version: 'PLANNER_V2_M42A1_READ_V1',
      contracts: { 'existing-my@V1': {} },
      executionEvidence: proof
        ? [
            {
              goal_key: JSON.stringify([plannerEntityKey(target.entity), target.goal]),
              facts_revision: 'facts',
              evidence_revision: 'EXECUTION:bound',
              state: 'REQUEST_READY',
              proof,
            },
          ]
        : [],
    },
  };
}
const proof = {
  version: 'PLANNER_EVIDENCE_V1',
  semanticRevision: 'EXECUTION:bound',
  reference: 'official-request:hash',
  entityKey: plannerEntityKey(target.entity),
  validatedFactsRevision: 'facts',
  goals: ['MY'],
  purpose: 'INVESTIGATION_NOT_APPLICATION',
  applicationAuthorized: false,
  authority: 'OFFICIAL',
  verdict: 'VERIFIED',
  verifier: 'BOUNDED_OFFICIAL_INVESTIGATION_V1',
  snapshotDigest: 'a'.repeat(64),
  applicableModelYears: null,
  validFrom: '2026-12-31T22:00:00Z',
  validUntil: '2027-01-01T22:00:00Z',
};
describe('execution evidence read contract', () => {
  it('versions FIPE canonical context without asserting official evidence or coverage', () => {
    const t: PlannerTarget = {
      ...structuredClone(target),
      goal: 'FIPE',
      capabilities: [
        {
          id: 'existing-fipe',
          version: 'V1',
          goal: 'FIPE',
          scopes: ['MMV'],
          available: true,
          requiresProduct: false,
          requiresCanonicalMy: false,
          financialClass: 'ZERO_PROVIDER',
        },
      ],
    };
    const hash = 'd'.repeat(64),
      revision = 'FIPE_CONTEXT:' + hash;
    const p = {
      version: 'PLANNER_EVIDENCE_V1',
      semanticRevision: revision,
      entityKey: plannerEntityKey(t.entity),
      goals: ['FIPE'],
      validatedFactsRevision: t.factsRevision,
      reference: 'canonical-fipe-context:' + hash,
      authority: 'UNKNOWN',
      verdict: 'UNVERIFIED',
      verifier: 'CURRENT_CANONICAL_FIPE_CONTEXT_V1',
      snapshotDigest: null,
      purpose: 'INVESTIGATION_NOT_APPLICATION',
      applicationAuthorized: false,
      capability: 'existing-fipe@V1',
      maximumProviderCalls: 0,
      maximumUsd: 0,
      requestEvidenceVersion: 'c'.repeat(32),
    };
    const make = (proof: unknown, attempts: PlannerTarget['attempts'] = []) => ({
      snapshot: { capturedAt: at, targets: [{ ...t, attempts }] },
      m42a1: {
        version: 'PLANNER_V2_M42A1_READ_V1',
        contracts: {},
        executionEvidence: proof
          ? [
              {
                goal_key: JSON.stringify([plannerEntityKey(t.entity), 'FIPE']),
                facts_revision: t.factsRevision,
                evidence_revision: revision,
                candidate_hash: hash,
                state: 'REQUEST_READY',
                proof,
              },
            ]
          : [],
      },
    });
    expect(
      decidePlannerV2(normalizePlannerV2M42A1(make(null)).snapshot.targets[0]!, at).state,
    ).toBe('WAITING_EVIDENCE');
    const ready = normalizePlannerV2M42A1(make(p)).snapshot.targets[0]!;
    expect(decidePlannerV2(ready, at).state).toBe('READY');
    expect(ready.evidenceRevision).toBe(revision);
    expect(ready.evidence).toEqual([]);
    expect(ready.coverage).toEqual(t.coverage);
    const attempt = {
      id: 'old-context',
      status: 'COMPLETED' as const,
      outcome: 'INSUFFICIENT_EVIDENCE' as const,
      evidenceRevision: 'FIPE_CONTEXT:' + 'a'.repeat(64),
      paidSendRecorded: false,
      unknownReservation: false,
      retryAt: null,
      leaseValidUntil: null,
    };
    expect(
      decidePlannerV2(normalizePlannerV2M42A1(make(p, [attempt])).snapshot.targets[0]!, at).state,
    ).toBe('READY');
    expect(
      decidePlannerV2(
        normalizePlannerV2M42A1(make(p, [{ ...attempt, evidenceRevision: revision }])).snapshot
          .targets[0]!,
        at,
      ).state,
    ).toBe('WAITING_EVIDENCE');
    for (const change of [
      { authority: 'OFFICIAL' },
      { applicationAuthorized: true },
      { maximumUsd: 1 },
      { requestEvidenceVersion: null },
    ])
      expect(
        decidePlannerV2(normalizePlannerV2M42A1(make({ ...p, ...change })).snapshot.targets[0]!, at)
          .state,
      ).toBe('WAITING_EVIDENCE');
  });
  it('keeps missing, stale, cross-entity and forged application evidence non-ready', () => {
    for (const p of [
      undefined,
      { ...proof, validUntil: at },
      { ...proof, entityKey: 'other' },
      { ...proof, validatedFactsRevision: 'old' },
      { ...proof, applicationAuthorized: true },
    ]) {
      const t = normalizePlannerV2M42A1(input(p)).snapshot.targets[0]!;
      expect(
        decidePlannerV2(t, at).blockers.some(
          (b) => b.code === 'EXECUTION_SOURCE_EVIDENCE_REQUIRED',
        ),
      ).toBe(true);
    }
  });
  it('binds a bounded investigation without satisfaction or inferred MY', () => {
    const t = normalizePlannerV2M42A1(input(proof)).snapshot.targets[0]!;
    expect(decidePlannerV2(t, at).state).toBe('READY');
    expect(t.evidenceRevision).toBe('EXECUTION:bound');
    expect(t.coverage).toEqual(target.coverage);
    expect(t.identity.canonicalMy).toBe(false);
    expect(t.evidence[0]?.applicableModelYears).toBeNull();
  });
  it.each([
    ['PRICE_RESEARCH', 'PRODUCT'],
    ['SPEC_RESEARCH', 'PRODUCT'],
    ['PRICE_RESEARCH', 'MMV'],
    ['SPEC_RESEARCH', 'MMV'],
  ] as const)(
    'hands %s on %s to its native executor only after exact bounded verification',
    (goal, kind) => {
      const native = goal === 'PRICE_RESEARCH' ? 'existing-price' : 'existing-spec',
        capability = native + '@V1';
      const t: PlannerTarget = {
        ...structuredClone(target),
        entity: { ...target.entity, kind, id: '1173' },
        goal,
        identity: { mm: true, mmv: true, product: true, canonicalMy: true },
        capabilities: [
          {
            id: 'ENTITY_SOURCE_RESEARCH',
            version: 'V1',
            goal,
            scopes: ['PRODUCT', 'MMV'],
            available: true,
            requiresProduct: false,
            requiresCanonicalMy: false,
            financialClass: 'ZERO_PROVIDER',
          },
          {
            id: native,
            version: 'V1',
            goal,
            scopes: ['PRODUCT'],
            available: true,
            requiresProduct: true,
            requiresCanonicalMy: true,
            financialClass: goal === 'SPEC_RESEARCH' ? 'ZERO_PROVIDER' : 'PREFLIGHT_REQUIRED',
          },
          ...(kind === 'MMV'
            ? [
                {
                  id: 'EXISTING_CANONICAL_PRODUCT_BRIDGE',
                  version: 'M2_READ_V1',
                  goal,
                  scopes: ['MMV'],
                  available: true,
                  requiresProduct: true,
                  requiresCanonicalMy: true,
                  financialClass: goal === 'SPEC_RESEARCH' ? 'ZERO_PROVIDER' : 'PREFLIGHT_REQUIRED',
                } satisfies PlannerTarget['capabilities'][number],
              ]
            : []),
        ],
      };
      const e = {
        goal_key: JSON.stringify([plannerEntityKey(t.entity), goal]),
        facts_revision: 'facts',
        evidence_revision: 'EXECUTION:native',
        state: 'REQUEST_READY',
        candidate_hash: 'b'.repeat(64),
        proof: {
          ...proof,
          semanticRevision: 'EXECUTION:native',
          entityKey: plannerEntityKey(t.entity),
          goals: [goal],
          reference: 'official-request:' + 'b'.repeat(64),
          capability,
        },
      };
      const make = (evidence: unknown[]) => ({
        snapshot: { capturedAt: at, targets: [t] },
        m42a1: {
          version: 'PLANNER_V2_M42A1_READ_V1',
          contracts: {
            [capability]: {
              version: 'PLANNER_EXECUTION_CONTRACT_V1',
              executor: 'WORKER',
              financial_class: 'PREFLIGHT_REQUIRED',
            },
            'ENTITY_SOURCE_RESEARCH@V1': {
              version: 'PLANNER_EXECUTION_CONTRACT_V1',
              executor: 'WORKER',
              financial_class: 'ZERO_PROVIDER',
            },
            'EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1': {
              version: 'PLANNER_EXECUTION_CONTRACT_V1',
              executor: 'WORKER',
              financial_class: 'BY_GOAL',
            },
          },
          executionEvidence: evidence,
        },
      });
      const before = normalizePlannerV2M42A1(make([])).snapshot.targets[0]!;
      const fallback =
        kind === 'MMV' && goal === 'SPEC_RESEARCH'
          ? 'EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1'
          : 'ENTITY_SOURCE_RESEARCH@V1';
      expect(decidePlannerV2(before, at).capability).toBe(fallback);
      const after = normalizePlannerV2M42A1(make([e])).snapshot.targets[0]!;
      expect(decidePlannerV2(after, at)).toMatchObject({
        state: 'READY',
        capability,
        financialClass: 'PREFLIGHT_REQUIRED',
        satisfaction: null,
      });
      expect(after.coverage).toEqual(t.coverage);
      expect(after.identity).toEqual(t.identity);
      if (kind === 'MMV') {
        for (const identity of [
          { ...t.identity, product: false },
          { ...t.identity, canonicalMy: false },
        ]) {
          const guarded = normalizePlannerV2M42A1({
            ...make([e]),
            snapshot: {
              capturedAt: at,
              targets: [{ ...t, identity }],
            },
          }).snapshot.targets[0]!;
          expect(guarded.capabilities.find((c) => c.id === native)?.scopes).not.toContain('MMV');
          expect(decidePlannerV2(guarded, at).capability).not.toBe(capability);
        }
        const paid = normalizePlannerV2M42A1({
          ...make([e]),
          snapshot: {
            capturedAt: at,
            targets: [
              {
                ...t,
                attempts: [
                  {
                    id: 'bridge-paid',
                    status: 'COMPLETED',
                    evidenceRevision: 'EXECUTION:native',
                    outcome: 'INSUFFICIENT_EVIDENCE',
                    paidSendRecorded: true,
                    unknownReservation: false,
                    retryAt: null,
                    leaseValidUntil: null,
                  },
                ],
              },
            ],
          },
        }).snapshot.targets[0]!;
        expect(
          decidePlannerV2(paid, at).blockers.some((b) => b.code === 'UNCHANGED_PAID_EVIDENCE'),
        ).toBe(true);
      }
      for (const change of [
        { validUntil: at },
        { applicationAuthorized: true },
        { capability: 'another@V1' },
        { reference: 'official-request:tampered' },
      ]) {
        const guarded = normalizePlannerV2M42A1(make([{ ...e, proof: { ...e.proof, ...change } }]))
          .snapshot.targets[0]!;
        expect(decidePlannerV2(guarded, at).capability).toBe(fallback);
      }
      const unknown = {
        ...make([e]),
        snapshot: {
          capturedAt: at,
          targets: [
            {
              ...t,
              attempts: [
                {
                  id: 'prior',
                  status: 'FAILED',
                  evidenceRevision: 'older',
                  outcome: 'UNKNOWN',
                  unknownReservation: true,
                  paidSendRecorded: true,
                  retryAt: null,
                  leaseValidUntil: null,
                },
              ],
            },
          ],
        },
      };
      expect(decidePlannerV2(normalizePlannerV2M42A1(unknown).snapshot.targets[0]!, at).state).toBe(
        'RECONCILIATION_REQUIRED',
      );
    },
  );
});
