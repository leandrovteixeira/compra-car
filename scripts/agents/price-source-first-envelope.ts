import { createHash } from 'node:crypto';
import type { PriceAgent } from '@compra-car/core/agents';

export type SourceFirstPriceEnvelope = Readonly<{
  kind: 'PRICE_SOURCE_FIRST';
  market: 'BR';
  brand: string;
  maximumUsd: 0;
  maximumProviderCalls: 0;
  target: Readonly<{
    productId: string;
    mmvId: string;
    modelYear: number;
    model: string;
    version: string;
  }>;
  observation: Readonly<{
    currencyCode: 'BRL';
    msrpAmount: string;
    sourceUrl: string;
    contentHash: string;
  }>;
}>;
export function readSourceFirstPriceEnvelope(wire: string, hash: string): SourceFirstPriceEnvelope {
  if (createHash('sha256').update(wire).digest('hex') !== hash)
    throw Error('COST_PREVIEW_HASH_MISMATCH');
  const value = JSON.parse(wire) as SourceFirstPriceEnvelope;
  if (
    value.kind !== 'PRICE_SOURCE_FIRST' ||
    value.market !== 'BR' ||
    value.maximumUsd !== 0 ||
    value.maximumProviderCalls !== 0 ||
    !value.target?.productId ||
    !value.target.mmvId ||
    !Number.isInteger(value.target.modelYear) ||
    value.observation?.currencyCode !== 'BRL' ||
    !/^\d+\.\d{2}$/u.test(value.observation.msrpAmount) ||
    !/^[a-f0-9]{64}$/u.test(value.observation.contentHash)
  )
    throw Error('COST_FROZEN_PRICE_SCOPE_MISMATCH');
  return value;
}
/** A frozen operational packet must never be mistaken for a paid permit. */
export function validatePriceExecutionMode(
  input: {
    provider?: string;
    frozenPrice?: { wire?: string };
    expectedRequestHash?: string;
    supervisedPrice?: boolean;
  },
  boundedCompact: boolean,
): SourceFirstPriceEnvelope | undefined {
  if (input.provider === 'source-first') {
    return readSourceFirstPriceEnvelope(
      input.frozenPrice?.wire ?? '',
      input.expectedRequestHash ?? '',
    );
  }
  if ((input.supervisedPrice === true || input.frozenPrice !== undefined) && !boundedCompact)
    throw Error('COST_POLICY_NOT_ACTIVE');
  return undefined;
}
export function assertSourceFirstPriceResult(
  result: Awaited<ReturnType<PriceAgent['run']>>,
  frozen: SourceFirstPriceEnvelope,
): void {
  const target = result.targets[0];
  const observation = result.research.observations[0];
  if (
    result.targets.length !== 1 ||
    !target ||
    target.productId !== frozen.target.productId ||
    target.modelYear !== frozen.target.modelYear ||
    target.model !== frozen.target.model ||
    target.version !== frozen.target.version ||
    result.research.observations.length !== 1 ||
    !observation ||
    observation.msrpAmount !== frozen.observation.msrpAmount ||
    observation.currencyCode !== 'BRL' ||
    observation.ambiguityReasons.length ||
    (result.research.usage?.length ?? 0) > 0 ||
    !observation.evidence.some(
      (e) =>
        e.sourceUrl === frozen.observation.sourceUrl &&
        e.contentHash === frozen.observation.contentHash,
    )
  )
    throw Error('COST_FROZEN_PRICE_SCOPE_MISMATCH');
}
