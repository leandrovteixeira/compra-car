import { createHash, randomUUID } from 'node:crypto';
import {
  assertAgentUuid,
  canonicalAgentJson,
  type AgentObject,
  type AgentRunBundle,
} from '../agent-platform';
import {
  brandKey,
  connectorFingerprint,
  connectorMarket,
  connectorText,
  safeConnectorUrl,
  validateConnectorDefinition,
} from './brand-connector-validation';
import {evaluateBrandSourceCoverage} from './brand-source-coverage';
import {
  BRAND_ALIAS_TYPES,
  type BrandAliasResearch,
  type BrandConnectorResearch,
  type BrandConnectorResearchInput,
  type BrandConnectorResearchProvider,
} from './brand-connector-types';

/** Verified canonical GWM Brasil paths. Do not infer source URLs from page labels. */
const verifiedGwmPaths: Readonly<Record<string, string>> = {
  '/pt/mediacenter': '/pt/media-center',
  '/pt/etiquetas': '/pt/saiba-mais/etiquetas-carros',
  '/pt/condicoes-comerciais': '/pt/saiba-mais/condicoes-comerciais',
};
function canonicalKnownOfficialSource(url: string, brand: string, market: string): string {
  if (brandKey(brand) !== brandKey('GWM') || market !== 'BR') return url;
  const parsed = new URL(url);
  if (parsed.hostname !== 'www.gwmmotors.com.br' && parsed.hostname !== 'gwmmotors.com.br') return url;
  const replacement = verifiedGwmPaths[parsed.pathname];
  if (replacement) parsed.pathname = replacement;
  return parsed.href;
}

export class BrandConnectorAgent {
  constructor(private readonly research: BrandConnectorResearchProvider) {}
  async run(
    input: BrandConnectorResearchInput,
    runId = randomUUID(),
    provider = 'fixture',
  ): Promise<AgentRunBundle> {
    assertAgentUuid(runId);
    connectorText(input.brand, 100);
    connectorMarket(input.market);
    if (
      input.mode === 'health-check' &&
      (!input.activeConnector || input.activeConnector.status !== 'ACTIVE')
    )
      throw new Error('BRAND_CONNECTOR_REQUIRED');
    if (
      input.activeConnector &&
      (brandKey(input.activeConnector.brand) !== brandKey(input.brand) ||
        input.activeConnector.market !== input.market)
    )
      throw new Error('CONNECTOR_SCOPE_MISMATCH');
    if (input.mode === 'discover' && input.activeConnector)
      throw new Error('CONNECTOR_ALREADY_ACTIVE');
    const startedAt = new Date().toISOString();
    const result = await this.research.researchConnector(input);
    return mapBrandConnectorRun(input, result, runId, provider, startedAt);
  }
}
export function mapBrandConnectorRun(
  input: BrandConnectorResearchInput,
  result: BrandConnectorResearch,
  runId: string,
  provider: string,
  startedAt: string,
): AgentRunBundle {
  const brand = connectorText(input.brand, 100),
    market = connectorMarket(input.market);
  const observedBrandLabel = connectorText(result.observedBrandLabel, 100);
  const canonicalBrand = connectorText(result.canonicalBrand, 100);
  if (!Array.isArray(result.aliases) || result.aliases.length > 20)
    throw new Error('INVALID_CONNECTOR_RESEARCH');
  const aliases: BrandAliasResearch[] = [
    ...new Map(
      result.aliases.map((raw) => {
        const alias = connectorText(raw.alias, 100);
        const aliasType = raw.aliasType;
        const confidence = raw.confidence;
        const evidenceUrl = safeConnectorUrl(raw.evidenceUrl);
        const evidenceTitle = connectorText(raw.evidenceTitle, 500);
        const evidenceExcerpt = connectorText(raw.evidenceExcerpt, 1000);
        if (
          !BRAND_ALIAS_TYPES.includes(aliasType) ||
          !Number.isFinite(confidence) ||
          confidence < 0 ||
          confidence > 1 ||
          !evidenceUrl
        )
          throw new Error('INVALID_CONNECTOR_ALIAS');
        return [
          brandKey(alias),
          { alias, aliasType, confidence, evidenceUrl, evidenceTitle, evidenceExcerpt },
        ] as const;
      }),
    ).values(),
  ];
  if (
    input.activeConnector &&
    (brandKey(input.activeConnector.brand) !== brandKey(brand) ||
      input.activeConnector.market !== market)
  )
    throw new Error('CONNECTOR_SCOPE_MISMATCH');
  const noReplacement =
    input.mode === 'health-check' &&
    Array.isArray(result.candidateDomains) &&
    result.candidateDomains.length === 0;
  const proposal = validateConnectorDefinition(
    noReplacement
      ? { ...input.activeConnector, brand, market }
      : {
          brand,
          market,
          allowedDomains: result.candidateDomains,
          sourceEntries: result.sourceEntries.map((entry) => ({
            ...entry,
            url: canonicalKnownOfficialSource(entry.url, brand, market),
          })),
          searchHints: result.searchHints,
          terminologyHints: result.terminologyHints,
        },
  );
  if (
    result.market !== market ||
    brandKey(proposal.brand) !== brandKey(brand) ||
    proposal.market !== market ||
    !Number.isFinite(result.confidence) ||
    result.confidence < 0 ||
    result.confidence > 1 ||
    typeof result.driftDetected !== 'boolean'
  )
    throw new Error('INVALID_CONNECTOR_RESEARCH');
  const verificationSummary = connectorText(result.verificationSummary, 2000);
  if (
    !Array.isArray(result.warnings) ||
    result.warnings.length > 40 ||
    !Array.isArray(result.checksPerformed) ||
    result.checksPerformed.length > 100 ||
    !Array.isArray(result.evidence) ||
    !result.evidence.length ||
    result.evidence.length > 100
  )
    throw new Error('INVALID_CONNECTOR_RESEARCH');
  const warnings = result.warnings.map((w) => connectorText(w)),
    checksPerformed = result.checksPerformed.map((c) => connectorText(c));
  const observedEvidence = result.evidence.map((e) => {
    const url = safeConnectorUrl(e.url);
    if (!url) throw new Error('INVALID_CONNECTOR_EVIDENCE');
    return { url, title: connectorText(e.title), excerpt: connectorText(e.excerpt, 1000) };
  });
  const aliasEvidenceUrls = new Set(observedEvidence.map((e) => e.url));
  if (aliases.some((alias) => !aliasEvidenceUrls.has(alias.evidenceUrl)))
    throw new Error('CONNECTOR_ALIAS_EVIDENCE_REQUIRED');
  if (
    brandKey(canonicalBrand) !== brandKey(brand) &&
    !aliases.some((alias) => brandKey(alias.alias) === brandKey(brand))
  )
    throw new Error('CONNECTOR_TARGET_ALIAS_EVIDENCE_REQUIRED');
  if (
    !noReplacement &&
    !proposal.allowedDomains.every((d) =>
      observedEvidence.some(
        (e) => new URL(e.url).hostname === d || new URL(e.url).hostname.endsWith('.' + d),
      ),
    )
  )
    throw new Error('CONNECTOR_DOMAIN_EVIDENCE_REQUIRED');
  const sourceCounts = Object.fromEntries(
    [...new Set(proposal.sourceEntries.map(e => e.type))]
      .sort().map(type => [type, proposal.sourceEntries.filter(e => e.type === type).length]),
  );
  const sourceInventory = {
    total: proposal.sourceEntries.length,
    byType: sourceCounts,
    productPages: proposal.sourceEntries.filter(e => e.type === 'MODEL_PAGE').length,
    // A commercial keyword is not an extracted amount nor a verified MSRP.
    productPagesWithPriceSignals: proposal.sourceEntries.filter(e =>
      e.type === 'MODEL_PAGE' &&
      /\b(?:BRL_AMOUNT_VISIBLE|PRICE_TERMS_ONLY|PRICE)\b/u.test(e.notes ?? ''),
    ).length,
    productPagesWithBrlAmount: proposal.sourceEntries.filter(e =>
      e.type === 'MODEL_PAGE' && /\bBRL_AMOUNT_VISIBLE\b/u.test(e.notes ?? ''),
    ).length,
    productPagesWithPriceTermsOnly: proposal.sourceEntries.filter(e =>
      e.type === 'MODEL_PAGE' && /\bPRICE_TERMS_ONLY\b/u.test(e.notes ?? ''),
    ).length,
    productPagesVerifiedFromIndex: proposal.sourceEntries.filter(e =>
      e.type === 'MODEL_PAGE' && (e.notes ?? '').includes('verified from official index'),
    ).length,
  };
  const sourceCrawlTelemetry = result.sourceCrawlTelemetry ?? null;
  const sourceCoverage=evaluateBrandSourceCoverage({
    sourceEntries:proposal.sourceEntries,
    ...(sourceCrawlTelemetry?{sourceCrawlTelemetry}:{}),
  });
  const fingerprint = connectorFingerprint(proposal);
  const proposedAliasKeys = [...new Set(aliases.map((alias) => brandKey(alias.alias)))].sort();
  const activeAliasKeys = [...new Set((input.activeIdentity?.aliases ?? []).map(brandKey))].sort();
  const identityDrift =
    input.mode === 'health-check' &&
    (
      !input.activeIdentity ||
      brandKey(input.activeIdentity.canonicalName) !== brandKey(canonicalBrand) ||
      JSON.stringify(activeAliasKeys) !== JSON.stringify(proposedAliasKeys)
    );
  const drift =
    input.mode === 'health-check' &&
    (noReplacement ||
      result.driftDetected ||
      identityDrift ||
      input.activeConnector?.fingerprint !== fingerprint ||
      result.confidence < 0.7 ||
      checksPerformed.length === 0 ||
      warnings.length > 0);
  const findingType =
    input.mode === 'discover'
      ? 'NEW_BRAND_CONNECTOR'
      : drift
        ? 'CONNECTOR_DRIFT'
        : 'CONNECTOR_HEALTHY';
  const completedAt = new Date().toISOString(),
    findingId = randomUUID();
  const payload: AgentObject = {
    observedBrandLabel,
    canonicalBrand,
    aliases: aliases as unknown as AgentObject[],
    identityDrift,
    warnings,
    verificationSummary,
    candidateDomains: noReplacement ? [] : proposal.allowedDomains,
    sourceEntries: proposal.sourceEntries as unknown as AgentObject[],
    sourceCoverage: [...new Set(proposal.sourceEntries.map((e) => e.type))],
    sourceInventory,
    sourceCapabilityCoverage:sourceCoverage as unknown as AgentObject,
    ...(sourceCrawlTelemetry ? { sourceCrawlTelemetry: { ...sourceCrawlTelemetry } } : {}),
    checksPerformed,
    connectorFingerprint: fingerprint,
    ...(input.activeConnector
      ? { previousConnectorFingerprint: input.activeConnector.fingerprint }
      : {}),
  };
  return {
    run: {
      id: runId,
      agentType: 'BRAND_CONNECTOR',
      status: 'COMPLETED',
      brand: proposal.brand,
      market: proposal.market,
      provider,
      runMode: input.mode,
      schemaVersion: sourceCrawlTelemetry ? '19C.4' : '19C.3',
      startedAt,
      completedAt,
      input: { brand: proposal.brand, market: proposal.market, mode: input.mode },
      summary: {
        findingType, confidence: result.confidence, canonicalBrand,
        aliasCount: aliases.length,
        sourceUrls: sourceInventory.total,
        sourceCoverageStatus:sourceCoverage.completeness,
        sourceCapabilitiesDiscovered:sourceCoverage.discoveredCapabilities,
        sourceCapabilitiesVerified:sourceCoverage.verifiedCapabilities,
        sourceCapabilitiesVariantVerified:sourceCoverage.variantVerifiedCapabilities,
        sourceCapabilitiesMissing:sourceCoverage.missingCapabilities,
        sourceCapabilitiesUnresolved:sourceCoverage.unresolvedCapabilities,
        modelPages: sourceInventory.productPages,
        modelPagesVerifiedFromIndex: sourceInventory.productPagesVerifiedFromIndex,
        modelPagesWithPriceSignals: sourceInventory.productPagesWithPriceSignals,
        modelPagesWithBrlAmount: sourceInventory.productPagesWithBrlAmount,
        modelPagesWithPriceTermsOnly: sourceInventory.productPagesWithPriceTermsOnly,
        sourcesByType: sourceCounts,
        ...(sourceCrawlTelemetry ? {
          httpRequests: sourceCrawlTelemetry.httpRequests,
          httpFailedRequests: sourceCrawlTelemetry.httpFailedRequests,
          httpRedirects: sourceCrawlTelemetry.httpRedirects,
          htmlBytesDownloaded: sourceCrawlTelemetry.htmlBytesDownloaded,
          crawlElapsedMs: sourceCrawlTelemetry.elapsedMs,
          crawlIndexPhaseMs: sourceCrawlTelemetry.indexPhaseMs,
          crawlProductPhaseMs: sourceCrawlTelemetry.productPhaseMs,
          productLinksFound: sourceCrawlTelemetry.productLinksFound,
          productPagesVerified: sourceCrawlTelemetry.productPagesVerified,
          productPagesWithBrlAmount: sourceCrawlTelemetry.productPagesWithBrlAmount,
          productPagesWithPriceTermsOnly: sourceCrawlTelemetry.productPagesWithPriceTermsOnly,
          productPagesFailed: sourceCrawlTelemetry.failedProductPages.length,
          configuratorsDiscovered: sourceCrawlTelemetry.configuratorsDiscovered ?? 0,
          configuratorsHttpVerified: sourceCrawlTelemetry.configuratorsHttpVerified ?? 0,
          configuratorsVariantVerified: sourceCrawlTelemetry.configuratorsVariantVerified ?? 0,
        } : {}),
      },
      configSnapshot: {
        connectorVersion: input.activeConnector?.version ?? null,
        brandIdentityId: input.activeIdentity?.id ?? null,
      },
      error: null,
      sourceCommitSha: null,
      createdBy: null,
      createdAt: startedAt,
      updatedAt: completedAt,
    },
    findings: [
      {
        finding: {
          id: findingId,
          runId,
          findingType,
          fingerprint: canonicalAgentJson([findingType, fingerprint]),
          subjectKey: canonicalAgentJson([proposal.market, brandKey(proposal.brand)]),
          title: proposal.brand + ' / ' + proposal.market + ' — ' + findingType,
          summary: verificationSummary,
          confidence: result.confidence,
          requiresReview: findingType !== 'CONNECTOR_HEALTHY',
          subject: {
            brand: proposal.brand,
            canonicalBrand,
            market: proposal.market,
            connectorVersion: input.activeConnector?.version ?? null,
          },
          proposal:
            findingType === 'CONNECTOR_HEALTHY' || noReplacement
              ? null
              : (proposal as unknown as AgentObject),
          payload,
          createdAt: completedAt,
          updatedAt: completedAt,
        },
        evidence: [
          ...new Map(observedEvidence.map((e) => [canonicalAgentJson(e), e])).entries(),
        ].map(([identity, e]) => ({
          id: randomUUID(),
          findingId,
          sourceType: 'OFFICIAL_DOMAIN_VERIFICATION',
          sourceUrl: e.url,
          sourceDomain: new URL(e.url).hostname,
          title: e.title,
          excerpt: e.excerpt,
          evidenceFingerprint: createHash('sha256').update(identity).digest('hex'),
          metadata: { candidateOnly: true, synthetic: provider === 'fixture' },
          capturedAt: completedAt,
          createdAt: completedAt,
        })),
      },
    ],
  };
}
