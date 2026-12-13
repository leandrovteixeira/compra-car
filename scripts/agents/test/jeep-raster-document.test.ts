import { describe, it, expect } from 'vitest';
import { readJeepRasterClaims, rasterClaimsHash } from '../jeep-raster-document';
import { originalRasterLabel } from '../jeep-raster-document-job';
import { jeepSpecFixture } from './jeep-spec-fixture';
describe('exact-byte verified raster document replay', () => {
  it.each([1240, 1241] as const)(
    'reads all technical/equipment regions without cross-trim inheritance for %s',
    (id) => {
      const rows = readJeepRasterClaims(jeepSpecFixture(id).snapshot);
      expect(rows).toHaveLength(id === 1240 ? 70 : 68);
      expect(new Set(rows.map((c) => c.ordinal)).size).toBe(rows.length);
      expect(rows.every((c) => c.page === 1 && c.sourceExcerpt && c.locator)).toBe(true);
      expect(rows.find((c) => c.targetCode === 'DM_0003')?.rawValue).toBe(
        id === 1240 ? '1640' : '1625',
      );
      expect(rows.find((c) => c.targetCode === 'DM_0005')?.rawValue).toBe(
        id === 1240 ? '204.4' : '192',
      );
      expect(rows.find((c) => c.targetCode === 'PW_0011')?.rawValue).toBe(
        id === 1240 ? '272' : '176',
      );
      expect(rows.find((c) => c.targetCode === 'PW_0020')?.rawValue).toBe(id === 1240 ? '9' : '6');
      expect(rows.some((c) => c.targetCode === 'SF_0024')).toBe(id === 1240);
      expect(rows.some((c) => c.targetCode === 'SF_0033')).toBe(id === 1241);
      expect(rows.some((c) => c.targetCode === 'PW_0005')).toBe(id === 1240);
      expect(rows.find((c) => c.label === 'Tração')?.targetCode).toBeNull();
      expect(rows.find((c) => c.label === 'Quantidade de airbags')?.targetCode).toBeNull();
      expect(
        rows.find((c) => c.label === 'Carregador de celular por indução')?.targetCode,
      ).toBeNull();
      expect(rows.some((c) => c.targetCode === 'EX_0041')).toBe(false); // programmability not printed
      expect(rows.find((c) => c.targetCode === 'EX_0037')).toMatchObject({
        kind: 'scale',
        rawValue: 'Elétrico panorâmico',
      });
      expect(rasterClaimsHash(rows)).toMatch(/^[a-f0-9]{64}$/u);
    },
  );
  it('refuses unknown bytes, wrong MY and swapped identities', () => {
    const s = jeepSpecFixture().snapshot;
    for (const changed of [
      { ...s, pdfSha256: 'a'.repeat(64) },
      { ...s, modelYear: 2026 },
      { ...s, mmvId: jeepSpecFixture(1241).snapshot.mmvId },
    ])
      expect(() => readJeepRasterClaims(changed as typeof s)).toThrow(
        'SPEC_RASTER_IDENTITY_OR_HASH_UNVERIFIED',
      );
  });
  it('reuses original finding concepts and does not turn generic level II into separate ADAS claims', () => {
    expect(originalRasterLabel('PW_0011', 'Potência máxima (cv)')).toBe('Potência máxima');
    expect(originalRasterLabel('EX_0037', 'Teto solar')).toBe('Teto solar panorâmico');
    const r = readJeepRasterClaims(jeepSpecFixture(1241).snapshot);
    expect(
      r.find((c) => c.label === 'Tecnologias semiautônomas de nível II')?.targetCode,
    ).toBeNull();
    expect(r.find((c) => c.targetCode === 'AD_0009')?.sourceExcerpt).toContain(
      'Piloto automático adaptativo',
    );
  });
});
