import { describe, it, expect } from 'vitest';
import { extractSourceDocument } from '../src/agents/source-semantics';
import {
  assessSourceVehicle,
  assessSourceApplicability,
  reconcileSourceIdentity,
  semanticDigest,
  SOURCE_SEMANTIC_VALIDATION,
  type SourceSemanticEvidence,
} from '../src/agents/source-semantic-validation';
const at = '2026-12-31T18:00:00Z';
function extract(html: string, sourceType = 'MODEL_PAGE') {
  return extractSourceDocument({
    html,
    brand: 'Example',
    url: 'https://manufacturer.example/model',
    sourceType,
    knownModels: ['Model A', 'Model B'],
    observedAt: at,
  })!;
}
function proof(
  context: string,
  extra: Partial<SourceSemanticEvidence> = {},
): SourceSemanticEvidence {
  return {
    version: SOURCE_SEMANTIC_VALIDATION,
    sectionId: 'main:1',
    role: 'MAIN',
    context,
    contextDigest: semanticDigest(context),
    pageHeading: 'Model A',
    publishedAt: null,
    sourceType: 'MODEL_PAGE',
    observedAt: at,
    ...extra,
  };
}
const assess = (context: string, e?: SourceSemanticEvidence) =>
  assessSourceApplicability({
    context,
    model: 'Model A',
    version: 'PHEV34',
    evaluatedAt: at,
    evidence: e,
  });
describe('shared source semantic validation', () => {
  it('keeps an explicitly old structured model year attached to otherwise undated primary text', () => {
    const html =
      '<main><h1>Model A</h1><p>Model A PHEV34</p></main><script type="application/ld+json">' +
      JSON.stringify({
        '@type': 'Vehicle',
        brand: 'Example',
        model: 'Model A',
        vehicleConfiguration: 'PHEV34',
        vehicleModelDate: '2024',
      }) +
      '</script>';
    const d = extract(html);
    expect(assessSourceVehicle(d, d.vehicles[0]!, at).temporalStatus).toBe('HISTORICAL');
  });
  it('binds year and expiry in sibling paragraphs only within one commercial identity scope', () => {
    const d = extract(
      '<main><h1>Model A</h1><article><h2>Model A PHEV34</h2><p>MY2024/2025. Válidos até 31/12/2024.</p></article><article><h2>Model A PHEV35</h2><p>MY2027. Válidos até 31/12/2026.</p></article></main>',
    );
    expect(
      assessSourceVehicle(
        d,
        d.vehicles.find((v) => v.version === 'PHEV34')!,
        at,
      ).temporalStatus,
    ).toBe('EXPIRED');
    expect(
      assessSourceVehicle(
        d,
        d.vehicles.find((v) => v.version === 'PHEV35')!,
        at,
      ).eligibleForNewIdentity,
    ).toBe(true);
  });
  it('does not borrow a common multi-version period when its identity binding is ambiguous', () => {
    const d = extract(
      '<main><h1>Model A</h1><section><h2>Model A PHEV34</h2><h2>Model A PHEV35</h2><p>MY2024/2025. Válidos até 31/12/2024.</p></section></main>',
    );
    expect(d.vehicles.every((v) => !assessSourceVehicle(d, v, at).eligibleForNewIdentity)).toBe(
      true,
    );
  });
  it('separates a current main identity from a historical condition block and fake footer', () => {
    const d = extract(
      '<main><h1>Model A</h1><section>Model A PHEV35 MY2027</section><div class="legal">Model A PHEV34 MY2024/2025. Válidos até 31/12/2024.</div><div class="footer">Model B PHEV19</div></main>',
    );
    expect(
      assessSourceVehicle(
        d,
        d.vehicles.find((v) => v.version === 'PHEV35')!,
        at,
      ).eligibleForNewIdentity,
    ).toBe(true);
    expect(
      assessSourceVehicle(
        d,
        d.vehicles.find((v) => v.version === 'PHEV34')!,
        at,
      ).temporalStatus,
    ).toBe('EXPIRED');
    expect(
      assessSourceVehicle(
        d,
        d.vehicles.find((v) => v.version === 'PHEV19')!,
        at,
      ).eligibleForNewIdentity,
    ).toBe(false);
  });
  it('does not let a later footer occurrence replace current primary proof', () => {
    const d = extract(
      '<main><h1>Model A</h1><p>Model A PHEV34 MY2027</p><div class="legal">Model A PHEV34 MY2024/2025. Válidos até 31/12/2024.</div></main>',
    );
    expect(d.vehicles).toHaveLength(1);
    expect(assessSourceVehicle(d, d.vehicles[0]!, at).eligibleForNewIdentity).toBe(true);
  });
  it('rejects a different model mentioned on a primary model page without merging variants', () => {
    const d = extract('<main><h1>Model B</h1><p>Model A PHEV34</p></main>');
    expect(assessSourceVehicle(d, d.vehicles[0]!, at).reason).toBe('CROSS_MODEL_REFERENCE');
  });
  it('does not treat collection time, copyright or new tracking text as launch date', () => {
    const d = extract(
      '<meta property="article:published_time" content="2024-04-01"><main><h1>Model A</h1><p>Nova versão Model A PHEV34</p><footer>Copyright 2026</footer></main>',
      'MEDIA_CENTER',
    );
    expect(assessSourceVehicle(d, d.vehicles[0]!, at).reason).toBe('HISTORICAL_PUBLICATION');
  });
  it('requires a dated current launch in media sources', () => {
    const ctx = 'Marca lança nova versão Model A PHEV34 MY2027';
    expect(
      assess(ctx, proof(ctx, { sourceType: 'MEDIA_CENTER', publishedAt: '2026-12-01T12:00:00Z' }))
        .eligibleForNewIdentity,
    ).toBe(true);
    expect(assess(ctx, proof(ctx, { sourceType: 'MEDIA_CENTER' })).eligibleForNewIdentity).toBe(
      false,
    );
    expect(
      assess(ctx, proof(ctx, { sourceType: 'MEDIA_CENTER', publishedAt: '2027-01-01T12:00:00Z' }))
        .temporalStatus,
    ).toBe('FUTURE');
  });
  it('keeps current qualifying terms available but never promotes terms alone to a new MMV', () => {
    const ctx = 'Model A PHEV34 MY2027 R$ 200.000. Válidos até 31/12/2026.';
    const r = assess(ctx, proof(ctx, { role: 'COMMERCIAL_TERMS' }));
    expect(r.eligibleForNewIdentity).toBe(false);
    expect(r.validUntil).toBe('2026-12-31');
  });
  it('checks end date inclusively in BRT and never borrows another section validity', () => {
    const ctx = 'Model A PHEV34 MY2027. Válidos até 31/12/2026.';
    expect(assess(ctx, proof(ctx)).eligibleForNewIdentity).toBe(true);
    expect(
      assessSourceApplicability({
        context: ctx,
        model: 'Model A',
        version: 'PHEV34',
        evaluatedAt: '2027-01-01T03:00:00Z',
        evidence: proof(ctx),
      }).temporalStatus,
    ).toBe('EXPIRED');
  });
  it('recognizes explicit old MY and an expired range even without a new scope contract', () => {
    expect(assess('Model A PHEV34 MY2024/2025').reason).toBe('HISTORICAL_MODEL_YEAR_ONLY');
    expect(
      assess('Model A PHEV34, pedidos entre os dias 01/12/2024 e 31/12/2024.').temporalStatus,
    ).toBe('EXPIRED');
  });
  it('keeps legacy truncated snippets unverified rather than inferring current applicability', () => {
    expect(assess('Model A PHEV34').reason).toBe('PRIMARY_SCOPE_NOT_VERIFIED');
  });
  it('rejects altered scoped text and does not use a bare Product schema as MMV proof', () => {
    const ctx = 'Model A PHEV34';
    expect(
      assess(ctx, { ...proof(ctx), contextDigest: '0'.repeat(64) }).eligibleForNewIdentity,
    ).toBe(false);
    expect(extract('<main>Model A PHEV34</main>').vehicles[0]!.modelYear).toBeNull();
  });
  it('reconciles inactive products and MMVs without guessing rename or merging PHEV34/PHEV35', () => {
    const h = [
      {
        id: 'old-product',
        model: 'Model A',
        version: 'PHEV34',
        active: false,
        source: 'PRODUCT' as const,
        modelYear: 2025,
      },
    ];
    expect(reconcileSourceIdentity('Model A', 'PHEV34', h).state).toBe('KNOWN_HISTORICAL');
    expect(reconcileSourceIdentity('Model A', 'PHEV35', h).state).toBe('UNSEEN');
  });
  it('recovers the real legacy failure using the full bounded locator context', () => {
    const text =
      'x'.repeat(900) +
      'Model A PHEV34 MY2024/2025, pedidos entre os dias 01/12/2024 e 31/12/2024.';
    expect(
      assessSourceVehicle(
        { text },
        {
          model: 'Model A',
          version: 'PHEV34',
          modelYear: null,
          locator: 'literal-electric-version:900',
          excerpt: 'Model A PHEV34',
        } as never,
        at,
      ).temporalStatus,
    ).toBe('EXPIRED');
  });
});
