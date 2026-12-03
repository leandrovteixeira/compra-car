export const CONNECTOR_SOURCE_TYPES = [
  'MODEL_INDEX',
  'MODEL_PAGE',
  'CONFIGURATOR',
  'TECHNICAL_SHEET',
  'PRICE_LIST',
  'MEDIA_CENTER',
  'OTHER_OFFICIAL',
] as const;
export interface ConnectorSourceEntry {
  readonly type: (typeof CONNECTOR_SOURCE_TYPES)[number];
  readonly url: string;
  readonly priority: number;
  readonly notes?: string | null;
}
export interface BrandConnectorDefinition {
  readonly brand: string;
  readonly market: string;
  readonly allowedDomains: readonly string[];
  readonly sourceEntries: readonly ConnectorSourceEntry[];
  readonly searchHints: readonly string[];
  readonly terminologyHints: readonly string[];
}
export interface BrandConnectorTarget {
  readonly id: string;
  readonly brand: string;
  readonly brandKey: string;
  readonly market: string;
  readonly enabled: boolean;
  readonly origin: 'CATALOG' | 'MANUAL';
  readonly brandIdentityId: string | null;
  readonly createdBy: string | null;
  readonly createdAt: string;
  readonly updatedAt: string;
}
export interface BrandConnector extends BrandConnectorDefinition {
  readonly id: string;
  readonly targetId: string;
  readonly version: number;
  readonly status: 'ACTIVE' | 'SUPERSEDED';
  readonly fingerprint: string;
  readonly sourceFindingId: string | null;
  readonly activatedBy: string | null;
  readonly activatedAt: string;
  readonly supersededAt: string | null;
  readonly createdAt: string;
}
export interface BrandIdentityResolution {
  readonly id: string;
  readonly market: string;
  readonly canonicalName: string;
  readonly canonicalKey: string;
  readonly aliases: readonly string[];
}

export interface BrandConnectorRepository {
  listTargets(): Promise<readonly BrandConnectorTarget[]>;
  getTarget(brand: string, market: string): Promise<BrandConnectorTarget | null>;
  addManualTarget(brand: string, market: string, actor: string): Promise<BrandConnectorTarget>;
  setEnabled(id: string, enabled: boolean): Promise<void>;
  syncCatalogBrands(market?: string): Promise<{ added: number; existing: number }>;
  getActiveConnector(brand: string, market: string): Promise<BrandConnector | null>;
  resolveBrandIdentity(brand: string, market: string): Promise<BrandIdentityResolution | null>;
  listConnectorVersions(targetId: string): Promise<readonly BrandConnector[]>;
  listMissingConnectorTargets(): Promise<readonly BrandConnectorTarget[]>;
  /** Atomic review recheck, supersession and insertion; never expose standalone supersession. */
  activateConnector(findingId: string, actor: string): Promise<BrandConnector>;
}
export const BRAND_ALIAS_TYPES = [
  'OFFICIAL_SHORT_NAME',
  'LEGAL_NAME',
  'MARKETING_NAME',
  'LEGACY_CATALOG',
  'FORMER_NAME',
] as const;
export type BrandAliasType = (typeof BRAND_ALIAS_TYPES)[number];

export interface BrandAliasResearch {
  readonly alias: string;
  readonly aliasType: BrandAliasType;
  readonly confidence: number;
  readonly evidenceUrl: string;
  readonly evidenceTitle: string;
  readonly evidenceExcerpt: string;
}

export interface ConnectorEvidence {
  readonly url: string;
  readonly title: string;
  readonly excerpt: string;
}
export interface BrandSourceCrawlTelemetry {
  readonly indexPagesChecked: number;
  readonly productLinksFound: number;
  readonly productPagesVerified: number;
  readonly addedProductPages: number;
  readonly productPagesWithBrlAmount: number;
  readonly productPagesWithPriceTermsOnly: number;
  readonly failedProductPages: readonly string[];
  /** Entry-point verification is not proof of selected-variant equipment. */
  readonly configuratorsDiscovered?: number;
  readonly configuratorsHttpVerified?: number;
  readonly configuratorsVariantVerified?: number;
  readonly httpRequests: number;
  readonly httpFailedRequests: number;
  readonly httpRedirects: number;
  readonly htmlBytesDownloaded: number;
  readonly elapsedMs: number;
  readonly indexPhaseMs: number;
  readonly productPhaseMs: number;
}

export interface BrandConnectorResearch {
  readonly sourceCrawlTelemetry?: BrandSourceCrawlTelemetry;
  /** Manufacturer-facing label observed on official sources. */
  readonly observedBrandLabel: string;
  /** Proposed canonical manufacturer identity. Human review still controls activation. */
  readonly canonicalBrand: string;
  /** Proposed aliases supported by explicit evidence. */
  readonly aliases: readonly BrandAliasResearch[];
  readonly market: string;
  readonly candidateDomains: readonly string[];
  readonly sourceEntries: readonly ConnectorSourceEntry[];
  readonly searchHints: readonly string[];
  readonly terminologyHints: readonly string[];
  readonly confidence: number;
  readonly warnings: readonly string[];
  readonly evidence: readonly ConnectorEvidence[];
  readonly verificationSummary: string;
  readonly checksPerformed: readonly string[];
  readonly driftDetected: boolean;
}
export interface BrandConnectorResearchInput {
  readonly brand: string;
  readonly market: string;
  readonly mode: 'discover' | 'health-check';
  readonly activeConnector?: BrandConnector;
  readonly activeIdentity?: BrandIdentityResolution | null;
}
export interface BrandConnectorResearchProvider {
  researchConnector(input: BrandConnectorResearchInput): Promise<BrandConnectorResearch>;
}
