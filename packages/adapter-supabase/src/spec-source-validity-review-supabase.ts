import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';
export class SpecSourceValidityReviewSupabaseAdapter {
  constructor(private readonly client: SupabaseClient) {
    assertLegacyServerRuntime();
  }
  async list() {
    const { data: policies, error } = await this.client
      .from('agent_spec_source_validities')
      .select(
        'id,status,brand,model,version_label,valid_from_my,checked_through_my,section_scope,source_review_case_id,source_document_id,applicability_evidence',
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
            .from('agent_review_cases')
            .select('id,status,revision,source_snapshot_fingerprint')
            .in('id', caseIds)
        : Promise.resolve({ data: [], error: null }),
      docIds.length
        ? this.client
            .from('agent_spec_documents')
            .select('id,source_url,content_sha256')
            .in('id', docIds)
        : Promise.resolve({ data: [], error: null }),
    ]);
    if (reviews.error || docs.error) throw Error('SPEC_SOURCE_VALIDITY_EVIDENCE_UNAVAILABLE');
    return { policies, reviews: reviews.data ?? [], docs: docs.data ?? [] };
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
