import { execFileSync } from 'node:child_process';
import { runInNewContext } from 'node:vm';
import ts from 'typescript';
import { describe, expect, it } from 'vitest';
import { canonicalProductPublicPriceAmount } from '../../../packages/core/src/admin/product-public-price';

// QA Web is independently deployed. Exercise its exact projection, without replacing it
// with the older Web tree on the Worker branch or deploying unrelated UI changes.
const webCommit = '6534f7b6ca014acabf41b7a2761e023cb503bdfd';
const source = execFileSync(
  'git',
  ['show', `${webCommit}:packages/core/src/agent-platform/reconciliation-review.ts`],
  { encoding: 'utf8' },
);
const compiled = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText;
const exports: Record<string, unknown> = {};
runInNewContext(compiled, {
  exports,
  require: (name: string) => {
    if (name !== '../admin/product-public-price')
      throw Error('Unexpected deployed projection dependency');
    return { canonicalProductPublicPriceAmount };
  },
});
const resolve = exports.resolvePriceReview as (...args: unknown[]) => {
  canDecide: boolean;
  canReject: boolean;
  commercialTerms: string;
  blockedReason: string | null;
};
const identity = {
  productId: 1173,
  mmvId: 'm',
  brand: 'GWM',
  model: 'Ora 5',
  version: 'BEV58',
  modelYear: 2027,
  active: true,
  mmvVerified: true,
  yearVerified: true,
};
const finding = {
  id: 'f',
  subject: { productId: '1173', mmvIdentity: 'm', modelYear: 2027 },
  proposal: { amount: '169990.00', currencyCode: 'BRL', priceType: 'msrp' },
  payload: { observedAmount: 169990 },
};
const proof = {
  sourceUrl: 'https://official.example/conditions',
  evidenceAt: '2026-12-29T12:00:00Z',
  observedAmount: '169990.00',
  verified: true,
  validNow: true,
  bonus: null,
  period: {
    startsOn: '2026-12-01',
    endsOn: '2026-12-31',
    effectiveStartsOn: '2026-12-01',
    priceType: 'msrp',
    commercialTerms: 'BEV58: reserva por Pix, estoque limitado.',
  },
};
describe('deployed QA Web price review contract compatibility', () => {
  it('enables approval and rejection with a segmented commercial contract', () => {
    expect(resolve(finding, identity, null, proof)).toMatchObject({
      canDecide: true,
      canReject: true,
      blockedReason: null,
      commercialTerms: proof.period.commercialTerms,
    });
  });
  it('blocks approval of expired verified evidence while preserving rejection', () => {
    expect(resolve(finding, identity, null, { ...proof, validNow: false })).toMatchObject({
      canDecide: false,
      canReject: true,
    });
  });
  it('keeps insufficient, altered-amount and unverified-MY evidence blocked', () => {
    expect(resolve(finding, identity, null, { ...proof, verified: false }).canDecide).toBe(false);
    expect(
      resolve(finding, identity, null, { ...proof, observedAmount: '149990.00' }).canDecide,
    ).toBe(false);
    expect(resolve(finding, { ...identity, yearVerified: false }, null, proof).canDecide).toBe(
      false,
    );
  });
});
