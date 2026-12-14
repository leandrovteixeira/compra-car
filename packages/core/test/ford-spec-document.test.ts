import { describe, expect, it } from 'vitest';
import {
  fordDocumentManifest,
  verifyFordDocument,
  verifyFordDocumentReference,
} from '../src/agents/ford-spec-document';
const mf = fordDocumentManifest('Transit Chassi', '350E MT', 2026)!;
function input() {
  return {
    model: mf.model,
    version: mf.version,
    modelYear: mf.modelYear,
    htmlUrl: mf.htmlUrl,
    pdfUrl: mf.pdfUrl,
    pdfSha256: mf.pdfSha256,
    html: `<span class="cmp-billboard__headline">Transit Chassi</span><a href="${mf.pdfUrl}">Ficha técnica</a><script>FMC.context.site.make="Ford";FMC.context.site.country="BR";FMC.context.vehicle={"displayName":"Transit Chassi","modelYear":"2026","trims":[{"trimName":"Transit Chassi 350E MT","displayName":"Transit Chassi 350E MT"}]};</script>`,
  };
}
describe('Ford verified document content and scope', () => {
  it('accepts a known body with explicit model, version and MY from the official page', () =>
    expect(verifyFordDocumentReference(input())).toEqual(mf));
  it('does not infer MY or compatibility from filename', () => {
    expect(() =>
      verifyFordDocumentReference({
        ...input(),
        html: input().html.replace('"modelYear":"2026"', '"modelYear":"2027"'),
      }),
    ).toThrow('FORD_SPEC_MODEL_YEAR_OR_VERSION_CONFLICT');
    expect(() => verifyFordDocumentReference({ ...input(), pdfSha256: 'f'.repeat(64) })).toThrow(
      'FORD_SPEC_DOCUMENT_UNVERIFIED',
    );
  });
  it('requires the exact official link and refuses another origin', () => {
    expect(() =>
      verifyFordDocumentReference({
        ...input(),
        html: input().html.replace(mf.pdfUrl, 'other.pdf'),
      }),
    ).toThrow('FORD_SPEC_DOCUMENT_NOT_LINKED');
    expect(() =>
      verifyFordDocumentReference({ ...input(), htmlUrl: 'https://example.com/transit/' }),
    ).toThrow('FORD_SPEC_DOCUMENT_UNVERIFIED');
  });
  it('refuses unreadable or changed PDF bytes', () =>
    expect(() =>
      verifyFordDocument({ ...input(), pdfBytes: new TextEncoder().encode('not a PDF') }),
    ).toThrow('FORD_SPEC_DOCUMENT_UNVERIFIED'));
  it('does not create a Vidrada or E-Transit scope from a Minibus or Transit sheet', () => {
    expect(fordDocumentManifest('Transit Minibus', 'Vidrada 410 MT', 2026)).toBeNull();
    expect(fordDocumentManifest('E-Transit Furgão', 'L3H3 350L', 2026)).toBeNull();
  });
  it('keeps MT/AT columns and curb weights separate', () => {
    const mt = fordDocumentManifest('Transit Minibus', '410L 14+1 MT', 2026)!;
    const at = fordDocumentManifest('Transit Minibus', '410L 14+1 AT', 2026)!;
    expect([mt.column, at.column]).toEqual([1, 5]);
    expect([
      mt.claims.find((c) => c.targetCode === 'PW_0020')?.rawValue,
      at.claims.find((c) => c.targetCode === 'PW_0020')?.rawValue,
    ]).toEqual(['6', '10']);
    expect([
      mt.claims.find((c) => c.targetCode === 'DM_0008')?.rawValue,
      at.claims.find((c) => c.targetCode === 'DM_0008')?.rawValue,
    ]).toEqual(['2779', '2828']);
  });
  it('preserves City body dimensions and the chassis autonomy caveat', () => {
    const van = fordDocumentManifest('Transit City', 'Furgão L1H1', 2027)!;
    const chassis = fordDocumentManifest('Transit City', 'Chassi L2H1', 2027)!;
    expect(van.claims.find((c) => c.targetCode === 'DM_0001')?.rawValue).toBe('4985');
    expect(chassis.claims.find((c) => c.targetCode === 'DM_0001')?.rawValue).toBe('5200');
    expect(chassis.claims.some((c) => c.targetCode === 'OW_0008')).toBe(false);
    expect(van.claims.some((c) => c.targetCode === 'PW_0004')).toBe(true);
  });
  it('never maps mirror-inclusive width or absent torque conversion by assumption', () => {
    const city = fordDocumentManifest('Transit City', 'Furgão L2H2', 2027)!;
    expect(city.claims.some((c) => c.targetCode === 'DM_0002' || c.targetCode === 'PW_0012')).toBe(
      false,
    );
  });
});
