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
  readonly id: string;
  readonly match: MmvMatchKind;
  readonly compatible: boolean;
  readonly differences: Readonly<Record<string, string>>;
}
export interface MmvResolutionSearch {
  readonly status: MmvMatchKind | 'NONE';
  readonly matches: readonly MmvResolutionMatch[];
}
export interface MmvResolutionCommand {
  readonly action: 'LINK' | 'CREATE';
  readonly identity: MmvResolutionIdentity;
  readonly findingFingerprint: string;
  readonly contextToken: string;
  readonly idempotencyKey: string;
  readonly mmvId: string | null;
  readonly confirmed: boolean;
  readonly distinctConfirmed: boolean;
  readonly sameProductConfirmed: boolean;
  readonly evidenceIds: readonly string[];
  readonly reference: { readonly url: string; readonly excerpt: string } | null;
  readonly note: string;
}
export interface MmvResolutionReceipt {
  readonly decisionId: string;
  readonly findingId: string;
  readonly action: 'LINK' | 'CREATE';
  readonly mmvId: string;
  readonly productId: string | null;
  readonly productReused: boolean;
  readonly dependencies: Readonly<Record<string, string>>;
  readonly replayed?: boolean;
}
