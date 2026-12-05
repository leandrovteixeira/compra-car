import { describe, expect, it } from 'vitest';
import { normalizeConfiguratorObservation, type ConfiguratorObservation } from './configurator-evidence';
import { handoffConfiguratorToSpecAgent27 } from './configurator-spec-handoff';
import { reconcileSpecDocuments27 } from '@compra-car/core/agents';

const target = { productId: 'qa-fixture-1', brand: 'Jeep', model: 'Compass', version: 'Sport', modelYear: 2027 };
function make(label: string, status: string, packageLabel?: string) {
  const input: ConfiguratorObservation = {
    identity: { brand: 'Jeep', model: 'Compass', version: 'Sport', modelYear: 2027, market: 'BR' },
    sourceUrl: 'https://www.jeep.com.br/compass/monte.html',
    observedAt: '2026-12-03T19:00:00Z',
    navigationPath: ['Compass', 'Sport', 'Equipamentos'],
    itemLabel: label,
    rawAvailability: status,
    evidenceText: label + ': ' + status,
    ...(packageLabel ? { packageLabel } : {}),
  };
  return normalizeConfiguratorObservation(input);
}
describe('configurator → Spec Agent read-only handoff', () => {
  it('provides per-item provenance and preserves STANDARD/OPTIONAL distinction', () => {
    const handoff = handoffConfiguratorToSpecAgent27([
      make('Freio de estacionamento eletronico', 'de série'),
      make('Teto solar', 'opcional', 'Pack Sky'),
    ], target);
    expect(handoff.document.completeEquipmentInventory).toBe(false);
    expect(handoff.document.observations.map((o) => o.value)).toEqual(['STANDARD', 'OPTIONAL']);
    expect(handoff.document.observations[1]?.feature).toBe('Pack Sky');
    expect(handoff.document.observations[0]?.evidence.documentHash).toMatch(/^[a-f0-9]{64}$/);
    expect(handoff.blockedCanonicalApplication).toBe(false);
  });
  it('projects explicit compound values as reviewable hints, not canonical writes', () => {
    const handoff = handoffConfiguratorToSpecAgent27([
      make("Rodas em liga aro 18'' e pneus 225/55", 'de série'),
    ], target);
    expect(handoff.document.observations).toHaveLength(1);
    expect(handoff.componentHints.map(h => h.key)).toEqual([
      'WHEEL_MATERIAL', 'WHEEL_DIAMETER', 'TIRE_SECTION_WIDTH', 'TIRE_ASPECT_RATIO',
    ]);
    expect(handoff.componentHints.every(h => h.status ===
      'CANDIDATE_REQUIRES_CANONICAL_MATCH')).toBe(true);
  });
  it('never converts unknown information into unavailable equipment', () => {
    const handoff = handoffConfiguratorToSpecAgent27([
      make('Itens de serie', 'Não foram encontrados itens de série'),
    ], target);
    expect(handoff.document.observations).toHaveLength(0);
    expect(handoff.skipped).toHaveLength(1);
    expect(handoff.blockedCanonicalApplication).toBe(true);
  });
  it('refuses any incorrect trim, MY or unresolved target', () => {
    expect(() => handoffConfiguratorToSpecAgent27([make('Airbags', 'de serie')], {
      ...target, modelYear: 2026,
    })).toThrow('CONFIGURATOR_SPEC_MMV_MISMATCH');
    expect(() => handoffConfiguratorToSpecAgent27([make('Airbags', 'de serie')], {
      ...target, productId: '',
    })).toThrow('CONFIGURATOR_SPEC_TARGET_UNRESOLVED');
  });
  it('reuses the actual Spec Agent reconciler without automatically inferring absences', () => {
    const handoff = handoffConfiguratorToSpecAgent27([make('Airbags', 'de serie')], target);
    const result = reconcileSpecDocuments27({
      target, documents: [handoff.document],
      aliases: [{ alias: 'Airbags', specCode: 'SAFETY_AIRBAG', approved: true }],
      binaryCatalog: ['SAFETY_AIRBAG', 'SUNROOF'],
      budgetUsd: 2,
    });
    expect(result.telemetry.deterministicMatches).toBe(1);
    expect(result.specs.some((s) => s.specCode === 'SUNROOF' && s.value === 'NOT_AVAILABLE')).toBe(false);
  });
});
