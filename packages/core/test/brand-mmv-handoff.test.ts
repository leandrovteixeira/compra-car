import { describe, expect, it } from 'vitest';
import {
  classifyFordIdentitySource,
  classifiedSourceFingerprint,
  reconcileClassifiedMmvSources,
  type ClassifiedBrandSource,
} from '../src/agents/brand-mmv-handoff';
import type { CanonicalMmv } from '../src/agents/mmv-apply-contract';

const input = {
  url: 'https://www.ford.com.br/product/',
  sourceType: 'MODEL_PAGE',
  sha256: 'a'.repeat(64),
  snapshotId: 'snapshot',
  httpStatus: 200,
};
function page(model: string, trims: unknown[], headline = model) {
  return `<span class="cmp-billboard__headline headline">${headline}</span><script>
    FMC.context.vehicle = ${JSON.stringify({ displayName: model, modelYear: '2026', trims })};
    FMC.context.site.make = "Ford";FMC.context.site.country = "BR";</script>`;
}
function legacy(version: string, title = version) {
  return `<title>${title}</title><div class="fds-billboard__content--title">Ranger</div>
    <div class="fds-billboard__content--body"><p>${version}</p></div>`;
}
const classify = (html: string) => classifyFordIdentitySource({ ...input, html });
describe('classified official Brand to MMV evidence', () => {
  it('extracts literal commercial labels and keeps conflicting MY separate', () => {
    const source = classify(legacy('XL 2.0 CH Diesel 4x4 MT 2027', 'XL 2.0 CH Diesel 4x4 MT 2026'));
    expect(source.status).toBe('VERIFIED');
    expect(source.variants[0]).toMatchObject({
      model: 'Ranger',
      version: 'XL 2.0 CH Diesel 4x4 MT',
      modelYear: null,
      yearObservations: [2026, 2027],
    });
  });
  it('does not derive identity or MY from a slug or an asset year', () => {
    expect(classify('<img src="/assets/Ranger-XL-2027.jpg">').status).toBe('NO_IDENTITY');
  });
  it('reads literal structured variants corroborated by visible product heading', () => {
    const source = classify(
      page('Transit Chassi', [
        { trimName: 'Transit Chassi 350E MT', displayName: 'Transit Chassi 350E MT' },
      ]),
    );
    expect(source.variants[0]).toMatchObject({
      model: 'Transit Chassi',
      version: '350E MT',
      modelYear: 2026,
    });
  });
  it('rejects visible/structured model contradiction found in real Transit Furgão', () => {
    const source = classify(page('E-Transit Furgão', [], 'Transit Furgão'));
    expect(source).toMatchObject({
      status: 'AMBIGUOUS',
      reason: 'VISIBLE_AND_STRUCTURED_MODEL_CONFLICT',
      variants: [],
    });
  });
  it('holds Vidrada label ambiguity without blocking the unambiguous Minibus trim', () => {
    const html =
      page('Transit Minibus', [
        { trimName: 'Transit Minibus 410L 14+1 MT', displayName: 'Transit Minibus 410L 14+1 MT' },
        {
          trimName: 'Transit Vidrada 410L L3H2 MT',
          displayName: 'Transit Minibus vidrada 410L L3H2 MT',
        },
      ]) + '<h3 class="modelName">Transit Vidrada 410L L3H2 MT</h3>';
    const source = classify(html);
    expect(source.status).toBe('AMBIGUOUS');
    expect(source.variants).toHaveLength(1);
    expect(source.ambiguities).toHaveLength(1);
  });
  it('accepts short trim names only when explicit visible cards corroborate them', () => {
    const html = page('Nova Transit City', [
      { trimName: 'Furgão L1H1', displayName: 'Ford Transit City L1H1 Van' },
    ]);
    expect(classify(html).variants).toHaveLength(0);
    expect(classify(html + '<h3 class="modelName">Furgão L1H1</h3>').variants).toHaveLength(1);
    expect(classify(html + '<h3 class="modelName">Furgão L1H1</h3>').model).toBe('Transit City');
  });
  it('never evaluates manufacturer JavaScript', () => {
    expect(
      classify(page('Transit', []) + 'FMC.context.vehicle = {trims: globalThis.sideEffect()};')
        .variants,
    ).toHaveLength(0);
  });
  it.each([
    'https://outside.example/page',
    'http://www.ford.com.br/page',
    'https://user:secret@www.ford.com.br/page',
  ])('rejects unqualified origin %s', (url) => {
    expect(classifyFordIdentitySource({ ...input, url, html: legacy('XL 2027') }).status).toBe(
      'UNAVAILABLE',
    );
  });
  it('rejects redirect outside the approved origin', () => {
    expect(
      classifyFordIdentitySource({
        ...input,
        html: legacy('XL 2027'),
        finalUrl: 'https://outside.example',
      }).reason,
    ).toBe('UNQUALIFIED_FINAL_ORIGIN');
  });
  it('keeps PDFs and financial/configuration pages as non-identity evidence', () => {
    expect(classifyFordIdentitySource({ ...input, sourceType: 'TECHNICAL_SHEET' }).reason).toBe(
      'NON_IDENTITY_SOURCE_TYPE',
    );
    expect(
      classifyFordIdentitySource({ ...input, sourceType: 'CONFIGURATOR' }).variants,
    ).toHaveLength(0);
  });
  it('has a stable semantic fingerprint when HTTP nonces/snapshot IDs change', () => {
    const source = classify(legacy('XL 2.0 CH Diesel 4x4 MT 2027'));
    expect(classifiedSourceFingerprint([source])).toBe(
      classifiedSourceFingerprint([{ ...source, sha256: 'b'.repeat(64), snapshotId: 'other' }]),
    );
    expect(classifiedSourceFingerprint([source])).not.toBe(
      classifiedSourceFingerprint([classify(legacy('XL 2.0 CH Diesel 4x4 AT 2027'))]),
    );
  });
  it('does not dispatch again merely because manufacturer cards were reordered', () => {
    const source = classify(
      page('Transit Chassi', [
        { trimName: 'Transit Chassi 350E MT', displayName: 'Transit Chassi 350E MT' },
        { trimName: 'Transit Chassi 470E MT', displayName: 'Transit Chassi 470E MT' },
      ]),
    );
    const reordered = {
      ...source,
      variants: [...source.variants].reverse().map((v) => ({ ...v, locator: 'new card index' })),
    };
    expect(classifiedSourceFingerprint([source])).toBe(classifiedSourceFingerprint([reordered]));
  });
});
describe('canonical identity reuse and ambiguity', () => {
  const mmv = {
    id: 'canonical',
    market: 'BR',
    brand: 'Ford',
    model: 'Ranger',
    officialVersionLabel: 'XL 2.0 CH Diesel 4x4 MT',
    identityKey: 'existing-key',
    status: 'ACTIVE',
  } as CanonicalMmv;
  it('reuses an existing exact identity without creating another MMV', () => {
    const source = classify(legacy('XL 2.0 CH Diesel 4x4 MT 2027'));
    expect(reconcileClassifiedMmvSources([source], [mmv])[0]).toMatchObject({
      kind: 'REUSE',
      mmvId: 'canonical',
      identityKey: 'existing-key',
    });
  });
  it('does not treat a richer XLS descriptor as a new version automatically', () => {
    const source = classify(legacy('XLS 2.0 Diesel 4x4 AT 2027'));
    expect(
      reconcileClassifiedMmvSources([source], [{ ...mmv, officialVersionLabel: 'XLS 2.0 4x4' }])[0]
        ?.kind,
    ).toBe('AMBIGUOUS');
  });
  it('creates only proven new versions and deduplicates identical source observations', () => {
    const source = classify(
      page('Transit Chassi', [
        { trimName: 'Transit Chassi 350E MT', displayName: 'Transit Chassi 350E MT' },
      ]),
    );
    expect(reconcileClassifiedMmvSources([source, source], [mmv])).toHaveLength(1);
    expect(reconcileClassifiedMmvSources([source], [mmv])[0]?.kind).toBe('CREATE');
  });
  it('requires persisted snapshots and actual hashes', () => {
    const source: ClassifiedBrandSource = { ...classify(legacy('XL 2027')), snapshotId: null };
    expect(reconcileClassifiedMmvSources([source], [])).toEqual([]);
  });
});
