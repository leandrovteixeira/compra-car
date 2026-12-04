import { expect, it } from 'vitest';
import { buildCompassIdentityPlan } from './configurator-mmv-qa-plan';

const capture = (version: string, manufacturerVersionCode: string) => ({
  identity: { market: 'BR', brand: 'Jeep', model: 'Compass', modelYear: 2027, version },
  manufacturerVersionCode,
  selectedTrimConfirmed: true,
  equipmentRefreshConfirmed: true,
  sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao',
  observedAt: '2026-12-04T12:00:00Z',
  locationCity: 'São Paulo',
  equipmentLabels: ['Sensor'],
});
const snapshot = {
  brandActive: true,
  fipeRows: 0,
  predecessorProducts: [
    { version: 'Sport 1.3 TGDI AT', model_year: 2026, is_active: true, mmv_id: null },
    { version: 'Sport 1.3 TGDI AT', model_year: 2026, is_active: false, mmv_id: null },
  ],
};
const batch = (...captures: ReturnType<typeof capture>[]) => ({
  schemaVersion: 'configurator-full-capture-v1',
  captures,
});

it('preserva os dois candidatos legados e deixa os identificadores canônicos pendentes', () => {
  const [sport, nightEagle] = buildCompassIdentityPlan(
    batch(
      capture('Sport Flex 2027', '675CA21'),
      capture('Longitude Night Eagle MHEV 2027', '675CD01'),
    ),
    snapshot,
  );
  expect(sport).toMatchObject({
    brandState: 'CONFIRMED',
    mmvId: null,
    productId: null,
    fipeCode: null,
    proposedWorkflow: 'MMV_DISCOVERY_RECONCILE_LEGACY',
    eligibleForSpecLink: false,
  });
  expect(sport?.predecessorCandidates).toHaveLength(2);
  expect(nightEagle?.proposedWorkflow).toBe('MMV_DISCOVERY_REVIEW_DISTINCT_VERSION');
});

it('rejeita reaproveitamento de MVS entre duas versões', () => {
  expect(() =>
    buildCompassIdentityPlan(
      batch(capture('Sport Flex 2027', '675CA21'), capture('Longitude Flex 2027', '675CA21')),
      snapshot,
    ),
  ).toThrow('COMPASS_UNVERIFIED_CAPTURE_IDENTITY');
});
