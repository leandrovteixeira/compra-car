import { vehicleTextComparisonKey as key } from '../admin/vehicle-text-normalization';
import { canonicalVehicleBrand, sameVehicleBrand } from './vehicle-brand-normalization';
import { normalizeDiscoveredVariantLabels } from './official-product-candidate-normalization';
import type { BrandConnectorResolver } from './brand-connector-resolver';
import { deduplicateOfficialCandidates } from './official-product-candidate-deduplication';
import { isOfficialProductCandidate } from './official-product-candidate-validation';
import { aggregateBodyModelProposals, proposeBodyModelResolution } from './mmv-body-model-resolver';
import { officialBrandSource, officialEvidenceUrl } from './official-product-sources';
import { isResolvedOfficialVariant } from './product-candidate-matcher';
import { assessSourceApplicability } from './source-semantic-validation';
import type {
  AgentMarketScope,
  CurrentMmvDiscoverySnapshot,
  OfficialProductCandidate,
  ProductEvidence,
  ProductResearchProvider,
  RejectedProductCandidate,
} from './new-product-check-types';

export class CurrentMmvDiscoveryAgent {
  constructor(
    private readonly dependencies: {
      readonly research: ProductResearchProvider;
      readonly now?: () => Date;
      readonly connectorResolver?: BrandConnectorResolver;
    },
  ) {}

  async run(scope: AgentMarketScope, runId: string): Promise<CurrentMmvDiscoverySnapshot> {
    if (!/^[a-zA-Z0-9-]{1,100}$/u.test(runId)) throw new Error('INVALID_RUN_ID');

    const sources = this.dependencies.connectorResolver?.resolveAlternates
      ? await this.dependencies.connectorResolver.resolveAlternates(scope)
      : [
          this.dependencies.connectorResolver
            ? await this.dependencies.connectorResolver.resolve(scope)
            : officialBrandSource(scope),
        ];
    const source = sources[0];
    if (!source) throw new Error('BRAND_CONNECTOR_REQUIRED');
    const canonicalBrand = canonicalVehicleBrand(source.brand);
    const normalizedScope: AgentMarketScope = { country: source.country, brand: canonicalBrand };
    const now = this.dependencies.now ?? (() => new Date());
    const startedAt = now().toISOString();
    let research: Awaited<ReturnType<ProductResearchProvider['researchProducts']>> | null = null;
    let researchError: unknown;
    for (const candidateSource of sources) {
      try {
        research = await this.dependencies.research.researchProducts(
          normalizedScope,
          candidateSource,
        );
        break;
      } catch (error) {
        researchError = error;
      }
    }
    if (!research) throw researchError ?? new Error('OPENAI_RESEARCH_FAILED');

    if (!Array.isArray(research.candidates) || research.candidates.length > 1000)
      throw new Error('INVALID_RESEARCH_RESULT');

    const accepted: OfficialProductCandidate[] = [];
    const rejectedCandidates: RejectedProductCandidate[] = [];
    let rejectedExternalSources = 0;

    research.candidates.forEach((raw, candidateIndex) => {
      if (!isOfficialProductCandidate(raw)) {
        rejectedCandidates.push({ candidateIndex, reason: 'INVALID_CANDIDATE' });
        return;
      }

      const evidence: ProductEvidence[] = [];
      for (const item of raw.evidence) {
        const url = officialEvidenceUrl(item.url, source);
        if (url)
          evidence.push({
            sourceKind: 'MANUFACTURER',
            url,
            title: item.title,
            excerpt: item.excerpt,
            evidenceType: item.evidenceType,
          });
        else rejectedExternalSources++;
      }

      if (!sameVehicleBrand(raw.brand, canonicalBrand)) {
        rejectedCandidates.push({ candidateIndex, reason: 'OUT_OF_SCOPE' });
        return;
      }
      if (!evidence.length) {
        rejectedCandidates.push({ candidateIndex, reason: 'NO_OFFICIAL_EVIDENCE' });
        return;
      }
      if (
        evidence.every((item) => {
          const assessment = assessSourceApplicability({
            context: [item.title, item.excerpt].filter(Boolean).join(' '),
            model: raw.model,
            version: raw.officialVersionLabel ?? raw.trim ?? '',
            evaluatedAt: startedAt,
          });
          return (
            assessment.temporalStatus === 'HISTORICAL' || assessment.temporalStatus === 'EXPIRED'
          );
        })
      ) {
        rejectedCandidates.push({ candidateIndex, reason: 'HISTORICAL_OR_EXPIRED_EVIDENCE' });
        return;
      }

      // Explicit projection strips provider-only fields. Published labels stay verbatim.
      accepted.push(
        normalizeDiscoveredVariantLabels({
          brand: canonicalBrand,
          model: raw.model,
          bodyStyle: raw.bodyStyle ?? null,
          taxonomy: raw.taxonomy,
          officialVersionLabel: raw.officialVersionLabel,
          trim: raw.trim,
          powertrainLabel: raw.powertrainLabel,
          engineDisplacement: raw.engineDisplacement,
          engineLabel: raw.engineLabel,
          propulsion: raw.propulsion,
          transmission: raw.transmission,
          drivetrain: raw.drivetrain,
          modelYear: raw.modelYear,
          confidence: raw.confidence,
          evidence,
          extractionWarnings: raw.extractionWarnings ?? [],
        }),
      );
    });

    const candidates = deduplicateOfficialCandidates(normalizedScope, accepted);
    const bodyModelProposals = aggregateBodyModelProposals(
      candidates.flatMap((candidate) => {
        const proposal = proposeBodyModelResolution(candidate);
        return proposal ? [proposal] : [];
      }),
    );
    return {
      schemaVersion: '20C.1',
      runId,
      startedAt,
      completedAt: now().toISOString(),
      brand: canonicalBrand,
      market: source.country,
      researchedCandidates: research.candidates.length,
      acceptedCandidates: candidates.length,
      modelsDiscovered: new Set(
        candidates
          .filter((candidate) => candidate.taxonomy === 'MODEL' || candidate.taxonomy === 'VARIANT')
          .map((candidate) => key(candidate.model)),
      ).size,
      variantsResolved: candidates.filter(isResolvedOfficialVariant).length,
      observations: accepted,
      candidates,
      bodyModelProposals,
      rejectedCandidates,
      rejectedExternalSources,
      researchMetadata: research.metadata,
    };
  }
}
