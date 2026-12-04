import { expect, it } from 'vitest';
import { StoredAgentPlatformRepository } from '@compra-car/core/agent-platform';
import { InMemoryAgentPlatformStore } from '@compra-car/core/agent-platform/testing';
import { buildCompassMmvDiscovery } from './configurator-compass-mmv-discovery';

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
