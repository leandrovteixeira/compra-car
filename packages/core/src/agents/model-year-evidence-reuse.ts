import { ModelYearAgent } from './model-year-agent';
import { mapModelYearRunToPlatform } from './model-year-platform-mapper';
import type { CanonicalMmv } from './mmv-apply-contract';
import type { CanonicalMmvModelYear, ModelYearFindingDraft } from './model-year-contract';
import type {
  CurrentMmvDiscoverySnapshot,
  OfficialProductCandidate,
  ProductEvidence,
} from './new-product-check-types';

export type ModelYearReuseSource = Readonly<{
  findingId: string;
  runId: string;
  candidate: Readonly<Record<string, unknown>>;
  evidence: readonly ProductEvidence[];
}>;
function distinctEvidence(evidence: readonly ProductEvidence[]): readonly ProductEvidence[] {
  return [
    ...new Map(
      evidence.map((item) => [
        JSON.stringify([item.url, item.title, item.excerpt, item.evidenceType, item.sourceKind]),
        item,
      ]),
    ).values(),
  ];
}
const key = (value: string) =>
  value
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/gu, '')
    .trim()
    .replace(/\s+/gu, ' ')
    .toLowerCase();

/** Only an explicit upstream year corroborated by its excerpt can become a MY proposal. */
export function reuseModelYearEvidence(
  input: Readonly<{
    runId: string;
    now: string;
    mmv: CanonicalMmv;
    knownYears: readonly CanonicalMmvModelYear[];
    sources: readonly ModelYearReuseSource[];
    evidenceVersion: string;
  }>,
) {
  const { mmv } = input;
  if (mmv.status !== 'ACTIVE' || mmv.market !== 'BR' || !mmv.officialVersionLabel)
    throw new Error('MODEL_YEAR_CANONICAL_MMV_REQUIRED');
  const scoped = input.sources.filter(
    ({ candidate: c }) =>
      typeof c.brand === 'string' &&
      key(c.brand) === key(mmv.brand) &&
      typeof c.model === 'string' &&
      key(c.model) === key(mmv.model) &&
      typeof c.officialVersionLabel === 'string' &&
      key(c.officialVersionLabel) === key(mmv.officialVersionLabel!),
  );
  const candidates: OfficialProductCandidate[] = scoped.flatMap(({ candidate: c, evidence }) => {
    const year = c.modelYear;
    if (typeof year !== 'number' || !Number.isInteger(year) || year < 2001 || year > 2100)
      return [];
    const proven = evidence.filter(
      (e) =>
        e.url.startsWith('https://') &&
        e.excerpt &&
        new RegExp(`\\b${year}\\b`, 'u').test(e.excerpt) &&
        key(e.excerpt).includes(key(mmv.model)) &&
        key(e.excerpt).includes(key(mmv.officialVersionLabel!)),
    );
    if (!proven.length) return [];
    return [
      {
        resolvedMmvId: mmv.id,
        brand: mmv.brand,
        model: mmv.model,
        officialVersionLabel: mmv.officialVersionLabel,
        trim: null,
        taxonomy: 'VARIANT',
        powertrainLabel: null,
        engineDisplacement: null,
        engineLabel: null,
        propulsion: null,
        transmission: null,
        drivetrain: null,
        productionYear: null,
        modelYear: year,
        confidence: typeof c.confidence === 'number' ? Math.min(1, Math.max(0, c.confidence)) : 0.8,
        evidence: distinctEvidence(proven),
      },
    ];
  });
  const uncertain = !candidates.length;
  // Carry related evidence for review without extracting a year from a version label.
  const reviewCandidate: OfficialProductCandidate = {
    resolvedMmvId: mmv.id,
    brand: mmv.brand,
    model: mmv.model,
    officialVersionLabel: mmv.officialVersionLabel,
    trim: null,
    taxonomy: 'VARIANT',
    powertrainLabel: null,
    engineDisplacement: null,
    engineLabel: null,
    propulsion: null,
    transmission: null,
    drivetrain: null,
    productionYear: null,
    modelYear: null,
    confidence: 0.5,
    evidence: distinctEvidence(input.sources.flatMap((s) => s.evidence)),
  };
  const discovery: CurrentMmvDiscoverySnapshot = {
    schemaVersion: '20C.1',
    runId: input.runId,
    startedAt: input.now,
    completedAt: input.now,
    brand: mmv.brand,
    market: 'BR',
    researchedCandidates: input.sources.length,
    acceptedCandidates: candidates.length,
    modelsDiscovered: 1,
    variantsResolved: 1,
    observations: uncertain ? [reviewCandidate] : candidates,
    candidates: uncertain ? [reviewCandidate] : candidates,
    bodyModelProposals: [],
    rejectedCandidates: [],
    rejectedExternalSources: 0,
    researchMetadata: {
      provider: 'reused-evidence',
      inputTokens: 0,
      outputTokens: 0,
      totalTokens: 0,
      webSearchCount: 0,
    },
  };
  const result = new ModelYearAgent().run({ discovery, mmvs: [mmv], knownYears: input.knownYears });
  const review: ModelYearFindingDraft = {
    findingType: 'PRODUCT_YEAR_UNCERTAIN',
    reasonCode: 'INSUFFICIENT_YEAR_EVIDENCE',
    mmvId: mmv.id,
    title: `${mmv.brand} ${mmv.model} ${mmv.officialVersionLabel}: MY não comprovado`,
    summary:
      'Evidências FIPE/MMV existentes não comprovam ano-modelo para esta identidade. Não inferir MY pelo nome da versão.',
    confidence: 0.5,
    requiresReview: true,
    subject: {
      mmvId: mmv.id,
      brand: mmv.brand,
      model: mmv.model,
      officialVersionLabel: mmv.officialVersionLabel,
      productionYear: null,
      modelYear: null,
    },
    proposal: null,
    payload: {
      reasonCode: 'INSUFFICIENT_YEAR_EVIDENCE',
      paidFallback: 'BOUNDED_ADMISSION_REQUIRED',
    },
  };
  const bundle = mapModelYearRunToPlatform(
    discovery,
    { findings: uncertain ? [review] : result.findings },
    { provider: 'reused-evidence' },
  );
  return {
    ...bundle,
    run: {
      ...bundle.run,
      input: {
        ...bundle.run.input,
        mmvId: mmv.id,
        evidenceVersion: input.evidenceVersion,
        sourceFindingIds: [...new Set(input.sources.map((s) => s.findingId))],
        sourceRunIds: [...new Set(input.sources.map((s) => s.runId))],
      },
      summary: {
        ...bundle.run.summary,
        aiCalls: 0,
        estimatedCostUsd: 0,
        resolvedModelYears: [...new Set(candidates.map((c) => c.modelYear))],
        uncertainTargets: uncertain ? 1 : 0,
      },
    },
  };
}
