export interface MmvResolutionIdentity {
  readonly brand: string;
  readonly model: string;
  readonly version: string;
  readonly powertrain: string | null;
  readonly propulsion: string | null;
  readonly bodyStyle: string | null;
}

export interface MmvResolutionEvidence {
  readonly id: string;
  readonly url: string;
  readonly title: string;
  readonly excerpt: string;
  readonly fingerprint: string;
  readonly sourceType: string;
}

export interface MmvResolutionContext {
  readonly selectedIdentityKey?: string | null;
  readonly availableIdentities?: readonly { readonly key: string; readonly label: string }[];
  readonly identityLevel?: 'MM' | 'MMV';
  readonly sourceKind?: 'AGENT_PLATFORM' | 'WATCHER' | 'CATALOG_MODEL';
  readonly findingId: string;
  readonly findingFingerprint: string;
  readonly contextToken: string;
  readonly scopeKey: string;
  readonly staleFinding: boolean;
  readonly product: {
    readonly id: string;
    readonly brand: string;
    readonly model: string;
    readonly version: string;
    readonly modelYear: number;
    readonly updatedAt: string;
  } | null;
  readonly agentIdentity: MmvResolutionIdentity;
  readonly currentIdentity: MmvResolutionIdentity;
  readonly evidence: readonly MmvResolutionEvidence[];
}

export type MmvMatchKind = 'EXACT' | 'ALIAS' | 'POSSIBLE_DUPLICATE';
export interface MmvResolutionMatch extends MmvResolutionIdentity {
  readonly kind?: 'CANONICAL_MM' | 'CANONICAL_MMV' | 'CATALOG_RECORD';
  readonly selectionToken?: string;
  readonly modelYear?: number | null;
  readonly level?: 'MM' | 'MMV';
  readonly id: string;
  readonly match: MmvMatchKind;
  readonly compatible: boolean;
  readonly differences: Readonly<Record<string, string>>;
}
export interface MmvResolutionSearch {
  readonly level?: 'MM' | 'MMV';
  readonly productContexts?: readonly {
    readonly id: string;
    readonly kind: 'PRODUCT_CONTEXT';
    readonly brand: string;
    readonly model: string;
    readonly version: string;
    readonly modelYear: number;
    readonly canonical: boolean;
  }[];
  readonly status: MmvMatchKind | 'NONE';
  readonly matches: readonly MmvResolutionMatch[];
}
export interface MmvResolutionCommand {
  readonly action: 'LINK' | 'CREATE' | 'REJECT';
  readonly identity: MmvResolutionIdentity;
  readonly findingFingerprint: string;
  readonly contextToken: string;
  readonly idempotencyKey: string;
  readonly mmvId: string | null;
  readonly selectionToken?: string | null;
  readonly confirmed: boolean;
  readonly distinctConfirmed: boolean;
  readonly sameProductConfirmed: boolean;
  readonly evidenceIds: readonly string[];
  readonly reference: { readonly url: string; readonly excerpt: string } | null;
  readonly note: string;
}
export interface MmvResolutionReceipt {
  readonly identityLevel?: 'MM' | 'MMV';
  readonly modelId?: string | null;
  readonly decisionId: string;
  readonly findingId: string;
  readonly action: 'LINK' | 'CREATE' | 'REJECT';
  readonly mmvId: string | null;
  readonly productId: string | null;
  readonly productReused: boolean;
  readonly dependencies: Readonly<Record<string, string>>;
  readonly replayed?: boolean;
}
