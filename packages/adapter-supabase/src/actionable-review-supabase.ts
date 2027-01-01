import type { SupabaseClient } from '@supabase/supabase-js';
import type { ReviewActionability, ReviewArchiveState } from '@compra-car/core/agent-platform';
import { assertLegacyServerRuntime } from './client';

export type ReviewInvestigation = {
  entity_id: string;
  entity_kind: 'FINDING' | 'CASE' | 'FIPE';
  agent: string;
  brand: string;
  model: string | null;
  version: string | null;
  title: string;
  run_id: string | null;
  observed_at: string;
  reason: string;
  recovery: string;
};
export type CompletedReviewDecision = {
  id: string;
  finding_id: string | null;
  run_id: string | null;
  agent: string;
  brand: string;
  model: string | null;
  version: string | null;
  title: string;
  decision: string;
  decided_at: string;
};
export class ActionableReviewSupabaseAdapter {
  async decisions(page = 1): Promise<{ items: CompletedReviewDecision[]; total: number }> {
    if (!Number.isSafeInteger(page) || page < 1) throw Error('INVALID_DECISION_PAGINATION');
    const { data, error, count } = await this.client
      .from('qa_review_completed_decisions')
      .select('*', { count: 'exact' })
      .order('decided_at', { ascending: false })
      .order('id')
      .range((page - 1) * 25, page * 25 - 1);
    if (error || !data || count === null) throw Error('REVIEW_DECISION_HISTORY_UNAVAILABLE');
    return { items: data as CompletedReviewDecision[], total: count };
  }
  async state(kind: 'FINDING' | 'CASE' | 'FIPE', id: string): Promise<ReviewArchiveState> {
    const { data, error } = await this.client.rpc('qa_actionable_review_state', { kind, ref: id });
    if (
      error ||
      !data ||
      !['ACTIVE', 'ARCHIVED', 'EXCLUDED', 'SUPPRESSED', 'RESOLVED', 'INVESTIGATING'].includes(
        data.state,
      )
    )
      throw Error('REVIEW_ACTIONABILITY_UNAVAILABLE');
    return data as ReviewArchiveState;
  }
  constructor(private readonly client: SupabaseClient) {
    assertLegacyServerRuntime();
  }

  async resolve(
    items: readonly { kind: string; id: string }[],
  ): Promise<Map<string, ReviewActionability>> {
    const result = new Map<string, ReviewActionability>();
    for (let start = 0; start < items.length; start += 100) {
      const { data, error } = await this.client.rpc('qa_review_actionability_batch', {
        items: items.slice(start, start + 100),
      });
      if (error || !Array.isArray(data)) throw Error('REVIEW_ACTIONABILITY_UNAVAILABLE');
      for (const row of data as { kind: string; id: string; contract: ReviewActionability }[]) {
        result.set(row.kind + ':' + row.id, row.contract);
      }
    }
    return result;
  }

  async investigations(
    page = 1,
    limit = 25,
  ): Promise<{ items: ReviewInvestigation[]; total: number }> {
    if (
      !Number.isSafeInteger(page) ||
      page < 1 ||
      !Number.isSafeInteger(limit) ||
      limit < 1 ||
      limit > 100
    )
      throw Error('INVALID_INVESTIGATION_PAGINATION');
    const { data, error, count } = await this.client
      .from('qa_review_investigations')
      .select('*', { count: 'exact' })
      .order('observed_at', { ascending: false })
      .order('entity_id')
      .range((page - 1) * limit, page * limit - 1);
    if (error || !data || count === null) throw Error('REVIEW_INVESTIGATIONS_UNAVAILABLE');
    return { items: data as ReviewInvestigation[], total: count };
  }
}
