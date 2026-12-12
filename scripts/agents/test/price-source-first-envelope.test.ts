import { createHash } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import {
  assertSourceFirstPriceResult,
  readSourceFirstPriceEnvelope,
  validatePriceExecutionMode,
  type SourceFirstPriceEnvelope,
} from '../price-source-first-envelope';
import type { PriceAgent } from '@compra-car/core/agents';
const frozen: SourceFirstPriceEnvelope = {
  kind: 'PRICE_SOURCE_FIRST',
  market: 'BR',
  brand: 'Jeep',
  maximumUsd: 0,
  maximumProviderCalls: 0,
  target: {
    productId: '1240',
    mmvId: 'mmv',
    modelYear: 2027,
    model: 'Compass',
    version: 'Blackhawk',
  },
  observation: {
    currencyCode: 'BRL',
    msrpAmount: '278990.00',
    sourceUrl: 'https://www.jeep.com.br/compass.html',
    contentHash: 'a'.repeat(64),
  },
};
const hash = (s: string) => createHash('sha256').update(s).digest('hex');
function result() {
  return {
    targets: [{ ...frozen.target }],
    research: {
      observations: [
        {
          msrpAmount: frozen.observation.msrpAmount,
          currencyCode: 'BRL',
          ambiguityReasons: [],
          evidence: [
            {
              sourceUrl: frozen.observation.sourceUrl,
              contentHash: frozen.observation.contentHash,
            },
          ],
        },
      ],
      usage: [],
    },
  };
}
describe('source-first Price zero-provider envelope', () => {
  it('admits frozen source-first work without a paid permit and keeps paid work closed', () => {
    const wire = JSON.stringify(frozen);
    expect(
      validatePriceExecutionMode(
        { provider: 'source-first', frozenPrice: { wire }, expectedRequestHash: hash(wire) },
        false,
      ),
    ).toEqual(frozen);
    expect(() =>
      validatePriceExecutionMode({ provider: 'compact-match', frozenPrice: { wire } }, false),
    ).toThrow('COST_POLICY_NOT_ACTIVE');
    expect(() =>
      validatePriceExecutionMode(
        { provider: 'source-first', frozenPrice: { wire }, expectedRequestHash: '0'.repeat(64) },
        false,
      ),
    ).toThrow('COST_PREVIEW_HASH_MISMATCH');
  });
  it('accepts only frozen zero-cost zero-call identity envelopes', () => {
    const wire = JSON.stringify(frozen);
    expect(readSourceFirstPriceEnvelope(wire, hash(wire))).toEqual(frozen);
    expect(() => readSourceFirstPriceEnvelope(wire, '0'.repeat(64))).toThrow(
      'COST_PREVIEW_HASH_MISMATCH',
    );
    const paid = JSON.stringify({ ...frozen, maximumProviderCalls: 1 });
    expect(() => readSourceFirstPriceEnvelope(paid, hash(paid))).toThrow(
      'COST_FROZEN_PRICE_SCOPE_MISMATCH',
    );
  });
  it('accepts the same canonical observation before persistence', () => {
    expect(() =>
      assertSourceFirstPriceResult(
        result() as unknown as Awaited<ReturnType<PriceAgent['run']>>,
        frozen,
      ),
    ).not.toThrow();
  });
  it('refuses price, identity, source changes and provider usage', () => {
    const changed = [result(), result(), result(), result()];
    changed[0]!.research.observations[0]!.msrpAmount = '1.00';
    changed[1]!.targets[0]!.productId = 'other';
    changed[2]!.research.observations[0]!.evidence[0]!.contentHash = 'b'.repeat(64);
    (changed[3]!.research.usage as unknown[]).push({ model: 'paid' });
    for (const r of changed)
      expect(() =>
        assertSourceFirstPriceResult(
          r as unknown as Awaited<ReturnType<PriceAgent['run']>>,
          frozen,
        ),
      ).toThrow('COST_FROZEN_PRICE_SCOPE_MISMATCH');
  });
});
