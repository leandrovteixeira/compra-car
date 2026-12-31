import { projectMmvGenerationReviewProposals } from './mmv-generation-review';
import type { MmvGenerationAssessmentProvider } from './mmv-generation-review';
import { projectCatalogMmvIdentities, projectCanonicalMmvIdentities } from './catalog-mmv-identity';
import type { BrandConnectorResolver } from './brand-connector-resolver';
import { CurrentMmvDiscoveryAgent } from './current-mmv-discovery-agent';
import { sameVehicleBrand } from './vehicle-brand-normalization';
import { vehicleTextComparisonKey as key } from '../admin/vehicle-text-normalization';
import { ProductCandidateMatcher } from './product-candidate-matcher';
import { aggregateProductFindings } from './product-finding-aggregation';
import type {
  AgentMarketScope,
  ProductResearchProvider,
  ProductCatalogReader,
  ReportWriter,
  NewProductCheckResult,
  MmvAmbiguityAdjudicator,
} from './new-product-check-types';
import type { CanonicalMmv } from './mmv-apply-contract';
export { isOfficialProductCandidate } from './official-product-candidate-validation';

export class NewProductCheckAgent {
  constructor(
    private readonly dependencies: {
      readonly research: ProductResearchProvider;
      readonly catalog: ProductCatalogReader;
      readonly reports: ReportWriter;
      readonly matcher?: ProductCandidateMatcher;
      readonly now?: () => Date;
      readonly connectorResolver?: BrandConnectorResolver;
      readonly canonicalMmvs?: () => Promise<readonly CanonicalMmv[]>;
      readonly ambiguityAdjudicator?: MmvAmbiguityAdjudicator;
      readonly generationAssessmentProvider?: MmvGenerationAssessmentProvider;
    },
  ) {}

  async run(scope: AgentMarketScope, runId: string): Promise<NewProductCheckResult> {
    const discovery = await new CurrentMmvDiscoveryAgent({
      research: this.dependencies.research,
      now: this.dependencies.now,
      connectorResolver: this.dependencies.connectorResolver,
    }).run(scope, runId);

    const normalizedScope: AgentMarketScope = {
      country: discovery.market,
      brand: discovery.brand,
    };
    const catalog = (await this.dependencies.catalog.readProducts(normalizedScope)).filter(
      (product) => sameVehicleBrand(product.brand, discovery.brand),
    );
    const legacyIdentities = projectCatalogMmvIdentities(catalog);
    const canonicalIdentities = this.dependencies.canonicalMmvs
      ? projectCanonicalMmvIdentities(
          (await this.dependencies.canonicalMmvs()).filter((mmv) =>
            sameVehicleBrand(mmv.brand, discovery.brand),
          ),
        )
      : [];
    const byCore = new Map(
      (this.dependencies.canonicalMmvs ? [] : legacyIdentities).map((identity) => [
        [identity.normalizedBrand, identity.normalizedModel, identity.normalizedVersion].join('|'),
        identity,
      ]),
    );
    for (const canonical of canonicalIdentities) {
      const core = [
        canonical.normalizedBrand,
        canonical.normalizedModel,
        canonical.normalizedVersion,
      ].join('|');
      const legacy = legacyIdentities.find(
        (item) =>
          [item.normalizedBrand, item.normalizedModel, item.normalizedVersion].join('|') === core,
      );
      if (byCore.get(core)?.catalogStatus === 'ACTIVE' && canonical.catalogStatus === 'INACTIVE')
        continue;
      byCore.set(core, legacy ? { ...canonical, productRows: legacy.productRows } : canonical);
    }
    const identities = [...byCore.values()];
    const matcher = this.dependencies.matcher ?? new ProductCandidateMatcher();
    const matches = [];
    for (const candidate of discovery.candidates) {
      let match = matcher.matchIdentities(normalizedScope, candidate, identities);
      if ('finding' in match && ['NEW_MODEL', 'NEW_VERSION'].includes(match.finding.type)) {
        const prior = legacyIdentities.filter(
          (i) =>
            i.normalizedModel === key(candidate.model) &&
            i.normalizedVersion === key(candidate.officialVersionLabel ?? candidate.trim ?? ''),
        );
        if (prior.length)
          match = {
            finding: {
              ...match.finding,
              type: 'AMBIGUOUS',
              reasonCode: 'AMBIGUOUS_IDENTITY',
              reason:
                'Known catalog occurrence requires a canonical link or reintroduction review; history does not prove a new identity.',
              matchedProductIds: prior.flatMap((i) => i.productRows.map((p) => p.id)),
              matchedProducts: prior.flatMap((i) => i.productRows),
            },
          };
      }
      if (
        'finding' in match &&
        match.finding.type === 'AMBIGUOUS' &&
        match.finding.matchedMmvIdentities.length > 0 &&
        this.dependencies.ambiguityAdjudicator
      ) {
        const adjudicated = await this.dependencies.ambiguityAdjudicator.adjudicate({
          scope: normalizedScope,
          candidate,
          possibleMmvs: match.finding.matchedMmvIdentities,
        });
        if (adjudicated) {
          match = matcher.matchIdentities(normalizedScope, adjudicated, identities);
        }
      }
      matches.push(match);
    }

    const matchedCandidates = matches.flatMap((match) =>
      'matched' in match ? [match.matched] : [],
    );
    const generationChangeProposals = this.dependencies.generationAssessmentProvider
      ? projectMmvGenerationReviewProposals({
          matches: matchedCandidates,
          assessments: await this.dependencies.generationAssessmentProvider.assess({
            scope: normalizedScope,
            matchedCandidates,
          }),
        })
      : [];
    const completedAt = (this.dependencies.now ?? (() => new Date()))().toISOString();
    const result: NewProductCheckResult = {
      schemaVersion: '20E.1',
      runId: discovery.runId,
      startedAt: discovery.startedAt,
      completedAt,
      brand: discovery.brand,
      market: discovery.market,
      researchedCandidates: discovery.researchedCandidates,
      acceptedCandidates: discovery.acceptedCandidates,
      modelsDiscovered: discovery.modelsDiscovered,
      variantsResolved: discovery.variantsResolved,
      knownProducts: catalog.length,
      canonicalProductRows: catalog.length,
      knownMmvIdentities: identities.length,
      matchedCandidates,
      findings: aggregateProductFindings(
        normalizedScope,
        matches.flatMap((match) => ('finding' in match ? [match.finding] : [])),
        discovery.observations,
      ),
      bodyModelProposals: discovery.bodyModelProposals,
      generationChangeProposals,
      rejectedCandidates: discovery.rejectedCandidates,
      rejectedExternalSources: discovery.rejectedExternalSources,
      researchMetadata: discovery.researchMetadata,
    };

    await this.dependencies.reports.write(result);
    return result;
  }
}
