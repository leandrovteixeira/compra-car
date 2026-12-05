import { expect, it } from 'vitest';
import { StoredAgentPlatformRepository } from '@compra-car/core/agent-platform';
import { InMemoryAgentPlatformStore } from '@compra-car/core/agent-platform/testing';
import { buildCompassMmvDiscovery } from './configurator-compass-mmv-discovery';
import {
  planCompassReview,
  prepareCompassIndividualReview,
  simulateCompassAcceptance,
} from './compass-mmv-review';
import { mmvApplyEligibility } from '@compra-car/core/agents';

const observed = [
  ['675CA21', 'SPORT FLEX', 'ICE', null, 'Sport 1.3 TGDI AT'],
  ['675CD21', 'LONGITUDE FLEX', 'ICE', null, 'Longitude 1.3 TGDI AT'],
  ['6751LZ1', 'BLACKHAWK HURRICANE FLEX', 'ICE', '4x4', 'Blackhawk 2.0 TGDI AT'],
  ['675CD01', 'LONGITUDE NIGHT EAGLE MHEV', 'MHEV', '4x2', null],
  ['675CJ01', 'SERIE S MHEV', 'MHEV', '4x2', 'Serie S 1.3 TGDI AT'],
] as const;
const schemaVersion = 'configurator-full-capture-v1';

function fixture() {
  return {
    schemaVersion,
    captures: observed.map(([mvs, trim, propulsion, drive]) => ({
      identity: {
        market: 'BR',
        brand: 'Jeep',
        model: 'Compass',
        modelYear: 2027,
        version: `COMPASS ${trim} 2027`,
      },
      manufacturerVersionCode: mvs,
      selectedTrimConfirmed: true,
      equipmentRefreshConfirmed: true,
      sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao',
      equipmentSourceUrl: `https://part-service.k8s.fcalatam.com.br/v2/item?market=pt-BR&mvsCode=${mvs}&year=2027`,
      observedAt: '2026-12-04T12:00:00Z',
      equipmentLabels: [
        'MODEL YEAR 2027',
        `Câmbio automático de ${drive === '4x4' ? 9 : 6} marchas`,
        `Motor Turbo Flex ${drive === '4x4' ? 'Hurricane' : propulsion === 'MHEV' ? 'MHEV' : 'T270'}`,
      ],
    })),
  };
}

const snapshot = {
  brandActive: true,
  fipeRows: 0,
  predecessorProducts: observed.flatMap(([mvs, , , , version]) =>
    version === null
      ? []
      : [true, false].map((is_active) => ({
          id: `${mvs}:${is_active}`,
          version,
          model_year: 2026,
          is_active,
          mmv_id: null,
        })),
  ),
};

it('deduplica snapshots distintos e bloqueia conflito de propulsão e evidência antiga', () => {
  const first = buildCompassMmvDiscovery(fixture(), snapshot);
  const next = fixture();
  next.captures.forEach((row) => {
    row.observedAt = '2026-12-05T12:00:00Z';
  });
  const second = buildCompassMmvDiscovery(next, snapshot);
  expect(second.run.id).not.toBe(first.run.id);
  const open = first.findings.map((entry, i) => ({ caseId: String(i), entry }));
  const now = Date.parse('2026-12-05T13:00:00Z');
  const plan = planCompassReview(second, open, now);
  expect(plan.map((row) => row.status)).toEqual(Array(5).fill('REUSE'));
  expect(
    planCompassReview(
      first,
      second.findings.map((entry, i) => ({ caseId: String(i), entry })),
      now,
    ).every((row) => row.status === 'STALE'),
  ).toBe(true);
  const conflicting = structuredClone(first);
  const entry = conflicting.findings[0]!;
  const changed = {
    ...entry,
    finding: {
      ...entry.finding,
      payload: {
        ...entry.finding.payload,
        structuredCandidate: {
          ...(entry.finding.payload.structuredCandidate as object),
          propulsion: 'MHEV',
        },
      },
    },
  };
  expect(planCompassReview(second, [{ caseId: 'conflict', entry: changed }], now)[0]!.status).toBe(
    'IDENTITY_CONFLICT',
  );
  expect(planCompassReview(second, [open[0]!, open[0]!], now)[0]!.status).toBe(
    'DUPLICATE_OPEN_CASES',
  );
  expect(
    planCompassReview(first, [], now + 8 * 86400000).every((row) => row.status === 'STALE'),
  ).toBe(true);
});

it('simula aceite individual no contrato MMV existente e entrega somente UUID canônico verificado à FIPE', () => {
  const bundle = buildCompassMmvDiscovery(fixture(), snapshot);
  const plan = planCompassReview(bundle, [], Date.parse('2026-12-04T13:00:00Z'));
  for (const item of plan) {
    const approval = { snapshotFingerprint: item.snapshotFingerprint, decision: 'ACCEPT' as const };
    const reviewed = prepareCompassIndividualReview(item, {
      ...approval,
      reasonCode: 'NEW_COMMERCIAL_VARIANT',
    });
    const eligibility = mmvApplyEligibility(
      {
        finding: reviewed.finding,
        run: bundle.run,
        evidence: reviewed.evidence,
        reviews: [],
        latestReview: {
          id: 'simulated-review',
          findingId: reviewed.finding.id,
          decision: 'ACCEPT',
          note: null,
          reviewedBy: null,
          createdAt: bundle.run.createdAt,
        },
      },
      { expectedFingerprint: reviewed.finding.fingerprint },
    );
    expect(eligibility.eligible).toBe(true);
    expect(reviewed.finding.id).not.toBe(item.entry.finding.id);
    expect(reviewed.evidence.every((e) => e.findingId === reviewed.finding.id)).toBe(true);
    expect(reviewed.finding.proposal.identities).toHaveLength(1);
    const candidate = item.entry.finding.payload.structuredCandidate as Record<string, string>;
    const canonical = {
      id: '11111111-1111-4111-8111-111111111111',
      status: 'ACTIVE',
      market: 'BR',
      brand: 'Jeep',
      model: 'Compass',
      officialVersionLabel: candidate.officialVersionLabel!,
      powertrainLabel: candidate.powertrainLabel!,
      propulsion: candidate.propulsion!,
    };
    expect(simulateCompassAcceptance(item, approval, canonical)).toMatchObject({
      dryRun: true,
      writes: 0,
      mmvId: canonical.id,
      allowPaidMy: false,
      modelYear: 2027,
    });
    expect(() =>
      simulateCompassAcceptance(item, { ...approval, snapshotFingerprint: 'old' }, canonical),
    ).toThrow();
    expect(() =>
      simulateCompassAcceptance(item, { ...approval, decision: 'DEFER' }, canonical),
    ).toThrow();
    expect(() =>
      simulateCompassAcceptance(item, approval, { ...canonical, propulsion: 'OTHER' }),
    ).toThrow();
    expect(() =>
      simulateCompassAcceptance(item, approval, { ...canonical, id: '675CA21' }),
    ).toThrow();
  }
  expect(bundle.findings.every((row) => row.finding.proposal === null)).toBe(true);
});

it('bloqueia planos conflitantes, observações futuras e snapshot alterado após o preflight', () => {
  const bundle = buildCompassMmvDiscovery(fixture(), snapshot);
  const plan = planCompassReview(bundle, [], Date.parse('2026-12-04T13:00:00Z'));
  const item = plan[0]!;
  expect(
    planCompassReview(bundle, [], Date.parse('2026-12-03T12:00:00Z')).every(
      (row) => row.status === 'STALE',
    ),
  ).toBe(true);
  const approval = {
    snapshotFingerprint: item.snapshotFingerprint,
    reasonCode: 'NEW_COMMERCIAL_VARIANT' as const,
  };
  for (const status of ['STALE', 'IDENTITY_CONFLICT', 'DUPLICATE_OPEN_CASES'])
    expect(() => prepareCompassIndividualReview({ ...item, status }, approval)).toThrow(
      'COMPASS_MANUAL_REVIEW_REQUIRED',
    );
  const mutated = {
    ...item,
    entry: {
      ...item.entry,
      finding: {
        ...item.entry.finding,
        summary: 'source changed after preflight',
      },
    },
  };
  expect(() => prepareCompassIndividualReview(mutated, approval)).toThrow(
    'COMPASS_MANUAL_REVIEW_REQUIRED',
  );
});

it('gera cinco findings de revisão com identidade, evidência e predecessores independentes', () => {
  const bundle = buildCompassMmvDiscovery(fixture(), snapshot);
  expect(bundle.run.agentType).toBe('MMV_DISCOVERY');
  expect(new Set(bundle.findings.map(({ finding }) => finding.fingerprint)).size).toBe(5);
  expect(new Set(bundle.findings.map(({ finding }) => finding.subjectKey)).size).toBe(5);
  for (const [mvs, trim, propulsion, drivetrain, predecessor] of observed) {
    const entry = bundle.findings.find(
      ({ finding }) => finding.subject.officialVersionLabel === `COMPASS ${trim} 2027`,
    )!;
    expect(entry.finding).toMatchObject({
      findingType: 'AMBIGUOUS_MMV',
      requiresReview: true,
      proposal: null,
      payload: {
        structuredCandidate: { modelYear: 2027, propulsion, drivetrain },
        compassConfigurator: {
          manufacturerVersionCode: mvs,
          predecessorCandidates:
            predecessor === null
              ? []
              : [false, true].map((active) => ({
                  version: predecessor,
                  modelYear: 2026,
                  active,
                  mmvId: null,
                })),
          fipeHandoff: 'BLOCKED_PENDING_CANONICAL_MMV_CONFIRMATION',
        },
      },
    });
    expect(entry.evidence.some((item) => item.sourceUrl.includes(`mvsCode=${mvs}&year=2027`))).toBe(
      true,
    );
  }
});

it('reutiliza os identificadores e mantém cinco achados na fila após repetir a carga', async () => {
  const input = fixture();
  const first = buildCompassMmvDiscovery(input, snapshot);
  const replay = buildCompassMmvDiscovery(
    { ...input, captures: [...input.captures].reverse() },
    {
      ...snapshot,
      predecessorProducts: [...snapshot.predecessorProducts].reverse(),
    },
  );
  expect(replay).toEqual(first);
  const repository = new StoredAgentPlatformRepository(new InMemoryAgentPlatformStore());
  await repository.persistRunBundle(first);
  await repository.persistRunBundle(replay);
  expect((await repository.listFindings({ review: 'OPEN' })).total).toBe(5);
});

it('rejeita lote incompleto, MVS duplicado e cruzamento de endpoint ou rótulo em cada uma das versões', () => {
  const input = fixture();
  expect(() =>
    buildCompassMmvDiscovery({ ...input, captures: input.captures.slice(1) }, snapshot),
  ).toThrow();
  for (const index of input.captures.keys()) {
    const other = input.captures[(index + 1) % input.captures.length]!;
    for (const replacement of [
      { equipmentSourceUrl: other.equipmentSourceUrl },
      { manufacturerVersionCode: other.manufacturerVersionCode },
      { equipmentLabels: ['MODEL YEAR 2027', 'Câmbio automático de 5 marchas'] },
      { identity: { ...other.identity, version: `${other.identity.version} incorreto` } },
    ]) {
      const captures = input.captures.map((item, i) =>
        i === index ? { ...item, ...replacement } : item,
      );
      expect(() => buildCompassMmvDiscovery({ ...input, captures }, snapshot)).toThrow();
    }
  }
});
