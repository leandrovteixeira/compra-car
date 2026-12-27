import { describe, expect, it, vi } from 'vitest';
import {
  NewProductCheckAgent,
  toyotaFixtureCandidates,
  toyotaFixtureCatalog,
  type CanonicalMmv,
} from '../src/agents';

describe('canonical identity discovery boundary', () => {
  const official = toyotaFixtureCandidates[0]!;
  const dependencies = {
    research: {
      researchProducts: async () => ({ candidates: [official], metadata: { provider: 'fixture' } }),
    },
    catalog: { readProducts: async () => toyotaFixtureCatalog },
    reports: { write: vi.fn(async () => undefined) },
  };
  it('does not treat unlinked catalog products as confirmed MMVs when the canonical service is available', async () => {
    const result = await new NewProductCheckAgent({
      ...dependencies,
      canonicalMmvs: async () => [],
    }).run({ country: 'BR', brand: 'Toyota' }, 'canonical-boundary');
    expect(result.matchedCandidates).toHaveLength(0);
    expect(result.findings.length).toBeGreaterThan(0);
  });
  it('reuses an operator-created MMV without inventing an agent source finding', async () => {
    const canonical: CanonicalMmv = {
      id: '00000000-0000-4000-8000-000000000001',
      market: 'BR',
      identityKey: 'fixture-canonical',
      brand: official.brand,
      model: official.model,
      officialVersionLabel: official.officialVersionLabel!,
      bodyStyle: official.bodyStyle ?? null,
      powertrainLabel: official.powertrainLabel,
      propulsion: official.propulsion,
      engineDisplacement: official.engineDisplacement,
      status: 'ACTIVE',
      visibility: 'PRIVATE',
      sourceFindingId: null,
      lastConfirmedFindingId: null,
      createdBy: null,
      createdAt: '2026-12-27T00:00:00Z',
      updatedAt: '2026-12-27T00:00:00Z',
    };
    const result = await new NewProductCheckAgent({
      ...dependencies,
      canonicalMmvs: async () => [canonical],
    }).run({ country: 'BR', brand: 'Toyota' }, 'canonical-reuse');
    expect(result.matchedCandidates).toHaveLength(1);
    expect(result.findings).toHaveLength(0);
    expect(result.matchedCandidates[0]!.matchedMmvIdentities[0]!.id).toBe(canonical.id);
  });
});
