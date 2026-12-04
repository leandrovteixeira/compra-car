import { prepareBrowserEvidenceForSpecAgent } from './browser-worker-handoff';
import { describe, expect, it } from 'vitest';
import { jeepApproved, jeepSource, runBrowserWorker } from './browser-worker';
import { jeepRequestAllowed, matchesJeepEquipment } from './browser-worker-jeep';

describe('worker de configurador', () => {
  it('rejeita lista antiga, lista truncada e lista vazia', () => {
    expect(matchesJeepEquipment(['Comum', 'Sport'], ['Comum', 'Longitude'])).toBe(false);
    expect(matchesJeepEquipment(['Comum'], ['Comum', 'Longitude'])).toBe(false);
    expect(matchesJeepEquipment([], [])).toBe(false);
    expect(matchesJeepEquipment(['Comum', 'Longitude'], ['Comum', 'Longitude'])).toBe(true);
  });

  it('rejeita páginas comerciais e hosts externos', () => {
    expect(
      jeepRequestAllowed(
        new URL('https://www.jeep.com.br/compass/monte.html?mvs=675CA21'),
        'document',
        true,
      ),
    ).toBe(true);
    expect(jeepRequestAllowed(new URL('https://www.jeep.com.br/comprar'), 'document', true)).toBe(
      false,
    );
    expect(jeepRequestAllowed(new URL('https://jeep.com.br.example.com/'), 'script', false)).toBe(
      false,
    );
  });

  it('bloqueia fontes sem aprovação antes de abrir o navegador', async () => {
    expect(jeepApproved(false)).toBe(false);
    expect(jeepApproved(true)).toBe(true);
    const result = await runBrowserWorker(jeepSource, {
      id: 'test',
      approved: false,
      signal: new AbortController().signal,
      limits: {
        durationMs: 1000,
        stepMs: 1000,
        requests: 1,
        navigations: 1,
        maxEvidence: 1,
        rssBytes: 1,
      },
    });
    expect(result).toMatchObject({
      state: 'BLOCKED',
      reason: 'SOURCE_NOT_AUTHORIZED',
      requests: 0,
    });
    expect(result.batch.captures).toEqual([]);
  });
});
it('reconcilia em leitura somente quando o MMV foi resolvido', () => {
  const identity = {
    brand: 'Jeep',
    model: 'Compass',
    version: 'Sport',
    modelYear: 2027,
    market: 'BR',
  };
  const input = {
    capture: {
      identity,
      sourceUrl: jeepSource.url,
      observedAt: '2026-12-04T12:00:00Z',
      equipmentLabels: ['Sensor de chuva', 'MODEL YEAR 2027', 'Sensor de chuva'],
      selectedTrimConfirmed: true,
      equipmentRefreshConfirmed: true,
      locationCity: 'São Paulo',
    },
    catalog: [{ code: 'BIN01', displayLabel: 'Sensor de chuva', type: 'binary', active: true }],
    approvedAliases: [
      {
        rawLabel: 'Sensor de chuva',
        targetSpecCode: 'BIN01',
        status: 'CONFIRMED' as const,
        market: 'BR',
        brand: 'Jeep',
        model: 'Compass',
      },
    ],
  };
  expect(prepareBrowserEvidenceForSpecAgent(input).reconciliation).toBeNull();
  const result = prepareBrowserEvidenceForSpecAgent({
    ...input,
    target: { ...identity, productId: 'fixture' },
  });
  expect(result.reconciliation?.changes).toHaveLength(1);
  expect(result.handoff?.document.completeEquipmentInventory).toBe(false);
  expect(result.blockedCanonicalApplication).toBe(true);
  expect(() =>
    prepareBrowserEvidenceForSpecAgent({
      ...input,
      target: { ...identity, modelYear: 2026, productId: 'fixture' },
    }),
  ).toThrow('CONFIGURATOR_SPEC_MMV_MISMATCH');
});
