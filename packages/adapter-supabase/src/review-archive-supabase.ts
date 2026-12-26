import type { SupabaseClient } from '@supabase/supabase-js';
import type { ReviewArchiveHistoryItem, ReviewArchiveState } from '@compra-car/core/agent-platform';
import { assertLegacyServerRuntime } from './client';

export class ReviewArchiveSupabaseAdapter {
  constructor(private readonly client: SupabaseClient) {
    assertLegacyServerRuntime();
  }

  async state(kind: 'FINDING' | 'CASE' | 'FIPE', id: string): Promise<ReviewArchiveState> {
    const { data, error } = await this.client.rpc('qa_review_state', { kind, ref: id });
    if (error || !data) throw new Error('REVIEW_ARCHIVE_STATE_UNAVAILABLE');
    const value = data as ReviewArchiveState;
    if (!['ACTIVE', 'ARCHIVED', 'EXCLUDED', 'SUPPRESSED', 'RESOLVED'].includes(value.state))
      throw new Error('INVALID_REVIEW_OPERATIONAL_STATE');
    return value;
  }

  async listActiveFindings<T>(): Promise<T[]> {
    const rows: T[] = [];
    for (let offset = 0; offset < 5000; offset += 500) {
      const { data, error } = await this.client
        .from('qa_operational_review_findings')
        .select(
          'id,run_id,finding_type,fingerprint,subject_key,title,summary,confidence,subject,proposal,payload,created_at',
        )
        .eq('requires_review', true)
        .eq('operational_state', 'ACTIVE')
        .order('created_at', { ascending: false })
        .order('id', { ascending: true })
        .range(offset, offset + 499);
      if (error || !data) throw new Error('REVIEW_INBOX_FINDINGS_UNAVAILABLE');
      rows.push(...(data as T[]));
      if (data.length < 500) return rows;
    }
    throw new Error('REVIEW_INBOX_PAGINATION_LIMIT');
  }

  async listActiveFipeCandidates() {
    const { data, error } = await this.client
      .from('qa_operational_fipe_candidates')
      .select(
        'id,mmv_id,fipe_code,fipe_model_label,match_confidence,decision,source_url,created_at',
      )
      .eq('decision', 'PENDING')
      .eq('operational_state', 'ACTIVE')
      .order('created_at', { ascending: false })
      .limit(50);
    if (error || !data) throw new Error('FIPE_REVIEW_CANDIDATES_UNAVAILABLE');
    return data;
  }

  async history(
    page = 1,
    limit = 25,
  ): Promise<{ items: ReviewArchiveHistoryItem[]; total: number }> {
    if (
      !Number.isSafeInteger(page) ||
      page < 1 ||
      !Number.isSafeInteger(limit) ||
      limit < 1 ||
      limit > 100
    )
      throw new Error('INVALID_ARCHIVE_PAGINATION');
    const { data, error, count } = await this.client
      .from('qa_review_archive_history')
      .select('*', { count: 'exact' })
      .order('archived_at', { ascending: false })
      .order('entity_kind')
      .order('entity_id')
      .range((page - 1) * limit, page * limit - 1);
    if (error || !data || count === null) throw new Error('REVIEW_ARCHIVE_HISTORY_UNAVAILABLE');
    return {
      total: count,
      items: data.map((row) => ({
        entityId: String(row.entity_id),
        entityKind: row.entity_kind,
        batchId: String(row.batch_id),
        batchStatus: row.batch_status,
        archivedAt: String(row.archived_at),
        reason: String(row.reason),
        classification: String(row.classification),
        originalDecision: row.original_decision ?? null,
        title: String(row.title),
        agent: String(row.agent),
        brand: String(row.brand),
        model: String(row.model),
        version: String(row.version),
        fingerprint: String(row.fingerprint),
        findingId: row.finding_id ?? null,
        runId: row.run_id ?? null,
        jobId: row.job_id ?? null,
        sourceUrl: row.source_url ?? null,
        modelYear: row.model_year ? Number(row.model_year) : null,
        reviews: [...(row.reviews ?? []), ...(row.identity_decisions ?? [])],
        caseDecisions: row.case_decisions ?? [],
      })),
    };
  }
}
