import type { SupabaseClient } from '@supabase/supabase-js';
import {
  resolvePriceReview,
  reviewProductId,
  type PriceReviewFinding,
  type ReviewProductIdentity,
  type PriceReviewContext,
  safeAgentSourceUrl,
  type PriceMyApplicability,
} from '@compra-car/core/agent-platform';
import { assertLegacyServerRuntime } from './client';
type PriceProofRow = {
  finding_id: string;
  source_url: string;
  evidence_at: string;
  observed_amount: number | string | null;
  period: {
    startsOn: string | null;
    endsOn: string | null;
    priceType: string;
    effectiveStartsOn?: string;
    commercialTerms?: string;
    myApplicabilityVerified?: boolean;
    applicability?: PriceMyApplicability;
  } | null;
  verified: boolean;
  valid_now: boolean;
  bonus: string | null;
};
export class PriceFindingReviewSupabaseAdapter {
  constructor(private readonly client: SupabaseClient) {
    assertLegacyServerRuntime();
  }
  async resolve(findings: readonly PriceReviewFinding[]): Promise<Map<string, PriceReviewContext>> {
    const result = new Map<string, PriceReviewContext>();
    for (let offset = 0; offset < findings.length; offset += 100) {
      const batch = findings.slice(offset, offset + 100);
      const ids = [
        ...new Set(
          batch
            .map((f) => reviewProductId(f.subject.productId))
            .filter((x): x is number => x !== null),
        ),
      ];
      const [products, reviews, evidence, prices] = await Promise.all([
        ids.length
          ? this.client
              .from('products')
              .select('id,mmv_id,brand,model,version,model_year,is_active')
              .in('id', ids)
          : Promise.resolve({ data: [], error: null }),
        this.client
          .from('agent_reviews')
          .select('id,finding_id,decision,created_at')
          .in(
            'finding_id',
            batch.map((f) => f.id),
          )
          .order('created_at', { ascending: false })
          .order('id', { ascending: false })
          .limit(5000),
        this.client.rpc('qa_s28h_price_review_evidence', { p_ids: batch.map((f) => f.id) }),
        ids.length
          ? this.client
              .from('product_public_prices')
              .select('id,product_id,source_snapshot')
              .eq('status', 'published')
              .in('product_id', ids)
          : Promise.resolve({ data: [], error: null }),
      ]);
      if (products.error || reviews.error || evidence.error || prices.error)
        throw Error('PRICE_REVIEW_CONTEXT_UNAVAILABLE');
      const mmvIds = [...new Set((products.data ?? []).map((p) => p.mmv_id).filter(Boolean))];
      const [mmvs, years] = await Promise.all([
        mmvIds.length
          ? this.client.from('catalog_mmvs').select('id,brand,model,status,market').in('id', mmvIds)
          : Promise.resolve({ data: [], error: null }),
        mmvIds.length
          ? this.client
              .from('catalog_mmv_model_years')
              .select('mmv_id,model_year,status')
              .in('mmv_id', mmvIds)
          : Promise.resolve({ data: [], error: null }),
      ]);
      if (mmvs.error || years.error) throw Error('PRICE_REVIEW_IDENTITY_UNAVAILABLE');
      const canonical = new Map<string, ReviewProductIdentity>(
        (products.data ?? []).map((p) => {
          const m = mmvs.data?.find((m) => m.id === p.mmv_id);
          return [
            String(p.id),
            {
              productId: Number(p.id),
              mmvId: p.mmv_id,
              brand: p.brand,
              model: p.model,
              version: p.version,
              modelYear: Number(p.model_year),
              active: p.is_active,
              mmvVerified:
                !!m &&
                m.status === 'ACTIVE' &&
                m.market === 'BR' &&
                m.brand.trim().toLocaleLowerCase('pt-BR') ===
                  p.brand.trim().toLocaleLowerCase('pt-BR') &&
                m.model.trim().toLocaleLowerCase('pt-BR') ===
                  p.model.trim().toLocaleLowerCase('pt-BR'),
              yearVerified: !!years.data?.some(
                (y) =>
                  y.mmv_id === p.mmv_id &&
                  Number(y.model_year) === Number(p.model_year) &&
                  y.status === 'ACTIVE',
              ),
            },
          ];
        }),
      );
      for (const f of batch) {
        const proof = (evidence.data as PriceProofRow[] | null)?.find((e) => e.finding_id === f.id);
        const latest = reviews.data?.find((r) => r.finding_id === f.id);
        const terminal = latest?.decision === 'ACCEPT' || latest?.decision === 'REJECT';
        const context = resolvePriceReview(
          f,
          canonical.get(String(f.subject.productId)),
          latest?.id ?? null,
          {
            sourceUrl: safeAgentSourceUrl(proof?.source_url ?? ''),
            evidenceAt: proof?.evidence_at ?? '',
            observedAmount: proof?.observed_amount,
            period: proof?.period ?? null,
            verified: proof?.verified === true,
            validNow: proof?.valid_now === true,
            bonus: proof?.bonus ?? null,
          },
        );
        const published = prices.data?.find(
          (p) => p.source_snapshot?.operatorReviewedFindingId === f.id,
        );
        result.set(f.id, {
          ...context,
          publishedPriceId: published ? String(published.id) : null,
          canDecide: context.canDecide && !terminal && !published,
          canReject: context.canReject && !terminal && !published,
        });
      }
    }
    return result;
  }
  decide(input: {
    findingId: string;
    fingerprint: string;
    expectedReviewId: string | null;
    decision: string;
    startsOn: string | null;
  }) {
    return this.client.rpc('s28_decide_price_finding', {
      p_finding: input.findingId,
      p_fingerprint: input.fingerprint,
      p_expected_review: input.expectedReviewId,
      p_decision: input.decision,
      p_starts_on: input.startsOn,
    });
  }
  confirmApplicability(input: {
    findingId: string;
    fingerprint: string;
    revision: number;
    inputHash: string;
    productId: number;
    sourceUrl: string;
    excerpt: string;
  }) {
    return this.client.rpc('qa_confirm_price_my', {
      p_finding: input.findingId,
      p_fingerprint: input.fingerprint,
      p_revision: input.revision,
      p_input_hash: input.inputHash,
      p_product: input.productId,
      p_source: input.sourceUrl,
      p_excerpt: input.excerpt,
    });
  }
}
