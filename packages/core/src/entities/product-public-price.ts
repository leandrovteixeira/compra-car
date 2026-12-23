export const PRICING_WORKFLOW_STATUSES = [
  'draft',
  'needs_review',
  'published',
  'rejected',
  'archived',
] as const;

export type PricingWorkflowStatus = (typeof PRICING_WORKFLOW_STATUSES)[number];

export interface ProductPublicPriceProduct {
  readonly id: string;
  readonly brand: string;
  readonly model: string;
  readonly version: string;
  readonly modelYear: string;
}

export interface ProductPublicPriceMoney {
  readonly amount: string;
  readonly currencyCode: 'BRL';
}

export interface MsrpReference {
  readonly amount: number | null;
  readonly currency: 'BRL' | null;
  readonly source: string | null;
  readonly effectiveStartsOn: string | null;
  readonly effectiveEndsOn: string | null;
  readonly lastObservedAt: string | null;
  readonly commercialTerms: string | null;
  readonly priceStatus: 'CURRENT' | 'LAST_KNOWN' | 'UNAVAILABLE';
  readonly isCurrent: boolean;
  readonly isLastKnown: boolean;
}

export interface ProductPublicPrice {
  readonly msrp?: MsrpReference;
  readonly id: string;
  readonly product: ProductPublicPriceProduct;
  readonly money: ProductPublicPriceMoney;
  readonly startsOn: string;
  readonly endsOn: string | null;
  readonly status: PricingWorkflowStatus;
  readonly publishedAt: string | null;
  readonly createdAt: string;
  readonly updatedAt: string;
  readonly lockVersion: number;
}

export const EDITABLE_PRODUCT_PUBLIC_PRICE_STATUSES = [
  'draft',
  'needs_review',
  'rejected',
] as const satisfies readonly PricingWorkflowStatus[];

export function isProductPublicPriceEditable(status: PricingWorkflowStatus): boolean {
  return EDITABLE_PRODUCT_PUBLIC_PRICE_STATUSES.includes(
    status as (typeof EDITABLE_PRODUCT_PUBLIC_PRICE_STATUSES)[number],
  );
}
