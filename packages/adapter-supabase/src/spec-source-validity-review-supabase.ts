import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';
import {
  officialReviewPdfUrl,
  reviewProductId,
  type SourceValidityReviewContext,
} from '@compra-car/core/agent-platform';
export class SpecSourceValidityReviewSupabaseAdapter {
  constructor(private readonly client: SupabaseClient) {
    assertLegacyServerRuntime();
  }
  /** Existing canonical receipts, including automatic applications; no operator decision is written. */
  async listAppliedCanonicalCases() {
    const rows: {
      id: string;
      source_ref: string;
      source_snapshot_fingerprint: string;
      status: string;
      revision: number;
    }[] = [];
    for (let offset = 0; offset < 5000; offset += 500) {
      const { data, error } = await this.client
        .from('agent_review_cases')
        .select('id,source_ref,source_snapshot_fingerprint,status,revision')
        .eq('source_kind', 'AGENT_PLATFORM')
        .or(
          'scope_key.like.s27d:spec-value:%,scope_key.like.s28b:raster-value:%,scope_key.like.s28d:my-canonical:%,scope_key.like.s28d:fipe-reconciled:%',
        )
        .order('created_at', { ascending: false })
        .range(offset, offset + 499);
      if (error || !data) throw Error('CANONICAL_REVIEW_RECEIPTS_UNAVAILABLE');
      rows.push(...data);
      if (data.length < 500) return { data: rows, error: null };
    }
    throw Error('CANONICAL_REVIEW_RECEIPTS_LIMIT');
  }
  async list() {
    const { data: policies, error } = await this.client
      .from('agent_spec_source_validities')
      .select(
        'id,status,brand,model,mmv_id,version_label,valid_from_my,checked_through_my,section_scope,source_review_case_id,source_document_id,source_run_id,source_scope_sha256,applicability_evidence,created_at',
      )
      .eq('market', 'BR')
      .in('brand', ['Ford', 'Jeep'])
      .order('created_at', { ascending: false })
      .limit(50);
    if (error || !policies) throw Error('SPEC_SOURCE_VALIDITY_UNAVAILABLE');
    const caseIds = policies.map((p) => p.source_review_case_id),
      docIds = policies.map((p) => p.source_document_id);
    const [reviews, docs] = await Promise.all([
      caseIds.length
        ? this.client
            .from('qa_operational_review_cases')
            .select('id,status,revision,source_snapshot_fingerprint,source_ref,case_kind')
            .in('id', caseIds)
            .eq('operational_state', 'ACTIVE')
        : Promise.resolve({ data: [], error: null }),
      docIds.length
        ? this.client
            .from('agent_spec_documents')
            .select('id,source_url,content_sha256,original_filename,source_authority')
            .in('id', docIds)
        : Promise.resolve({ data: [], error: null }),
    ]);
    if (reviews.error || docs.error) throw Error('SPEC_SOURCE_VALIDITY_EVIDENCE_UNAVAILABLE');
    return {
      policies: policies.filter((p) =>
        (reviews.data ?? []).some((c) => c.id === p.source_review_case_id),
      ),
      reviews: reviews.data ?? [],
      docs: docs.data ?? [],
    };
  }
  async listForInbox(): Promise<SourceValidityReviewContext[]> {
    const { policies, reviews, docs } = await this.list();
    if (!policies.length) return [];
    const [runs, decisions] = await Promise.all([
      this.client
        .from('agent_runs')
        .select('id,status,input')
        .in(
          'id',
          policies.map((v) => v.source_run_id),
        ),
      this.client
        .from('agent_spec_source_validity_decisions')
        .select('source_validity_id,decision,created_at')
        .in(
          'source_validity_id',
          policies.map((v) => v.id),
        )
        .order('created_at', { ascending: false }),
    ]);
    if (runs.error || decisions.error) throw Error('SPEC_SOURCE_VALIDITY_CONTEXT_UNAVAILABLE');
    const ids = [
      ...new Set(
        (runs.data ?? [])
          .map((r) => reviewProductId(r.input?.targetProductId))
          .filter((id): id is number => id !== null),
      ),
    ];
    const products = ids.length
      ? await this.client
          .from('products')
          .select('id,brand,model,version,model_year,mmv_id,is_active')
          .in('id', ids)
      : { data: [], error: null };
    const mmvIds = [...new Set(policies.map((v) => v.mmv_id))];
    const [mmvs, years] = await Promise.all([
      this.client.from('catalog_mmvs').select('id,status,market').in('id', mmvIds),
      this.client.from('catalog_mmv_model_years').select('mmv_id,model_year').in('mmv_id', mmvIds),
    ]);
    if (products.error || mmvs.error || years.error)
      throw Error('SPEC_SOURCE_VALIDITY_IDENTITY_UNAVAILABLE');
    return policies.map((v) => {
      const c = reviews.find((c) => c.id === v.source_review_case_id),
        d = docs.find((d) => d.id === v.source_document_id),
        r = runs.data?.find((r) => r.id === v.source_run_id);
      const p = products.data?.find(
        (p) => Number(p.id) === reviewProductId(r?.input?.targetProductId),
      );
      const url = officialReviewPdfUrl(d?.source_url, v.brand);
      const valid =
        !!c &&
        !!d &&
        !!p &&
        r?.status === 'COMPLETED' &&
        p.is_active &&
        p.mmv_id === v.mmv_id &&
        p.brand === v.brand &&
        p.model === v.model &&
        p.version === v.version_label &&
        Number(p.model_year) >= Number(v.valid_from_my) &&
        Number(p.model_year) <= Number(v.checked_through_my) &&
        !!mmvs.data?.some((m) => m.id === v.mmv_id && m.status === 'ACTIVE' && m.market === 'BR') &&
        !!years.data?.some(
          (y) => y.mmv_id === v.mmv_id && Number(y.model_year) === Number(p.model_year),
        ) &&
        c.case_kind === 'SPEC_SOURCE_VALIDITY' &&
        c.source_ref === d.id &&
        d.source_authority === 'MANUFACTURER' &&
        d.content_sha256 === v.source_scope_sha256 &&
        c.source_snapshot_fingerprint === d.content_sha256 &&
        r.input?.pdfSha256 === d.content_sha256 &&
        (v.section_scope === 'EQUIPMENT_5_COL' || r.input?.pdfUrl === d.source_url) &&
        url !== null;
      const status = c?.status;
      if (!['WAITING', 'POSTPONED', 'APPROVED', 'REJECTED'].includes(status))
        throw Error('SPEC_SOURCE_REVIEW_STATUS_INVALID');
      return {
        id: String(v.id),
        caseId: String(c!.id),
        runId: String(v.source_run_id),
        status: status as SourceValidityReviewContext['status'],
        sourceStatus: String(v.status),
        revision: Number(c!.revision),
        fingerprint: String(c!.source_snapshot_fingerprint),
        brand: String(v.brand),
        model: String(v.model),
        version: String(v.version_label),
        modelYear: Number(p?.model_year ?? v.valid_from_my),
        productId: p ? Number(p.id) : null,
        document: {
          id: String(d?.id ?? ''),
          name: String(d?.original_filename ?? 'Documento não identificado'),
          url,
          hash: String(d?.content_sha256 ?? ''),
        },
        applicability: v.applicability_evidence ?? {},
        canDecide: valid && v.status === 'PENDING' && ['WAITING', 'POSTPONED'].includes(status),
        blockedReason: valid
          ? null
          : 'O vínculo entre identidade, revisão e documento não foi comprovado. Recarregue ou verifique a origem.',
        observedAt: String(v.created_at),
        history: (decisions.data ?? [])
          .filter((d) => d.source_validity_id === v.id)
          .map((d) => ({ decision: String(d.decision), at: String(d.created_at) })),
      };
    });
  }
  async decide(input: { id: string; fingerprint: string; revision: number; decision: string }) {
    return this.client.rpc('s27f_decide_source_validity', {
      p_source_validity: input.id,
      p_fingerprint: input.fingerprint,
      p_revision: input.revision,
      p_decision: input.decision,
    });
  }
}
