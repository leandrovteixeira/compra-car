import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import { ReviewArchiveSupabaseAdapter } from '../src/review-archive-supabase';

function setup(body: unknown = [], count = 0) {
  const calls: URL[] = [];
  const client = createClient('https://qa.example.test', 'fixture-only', {
    auth: { persistSession: false },
    global: {
      fetch: async (input) => {
        calls.push(new URL(String(input)));
        return new Response(JSON.stringify(body), {
          headers: { 'Content-Type': 'application/json', 'Content-Range': `0-0/${count}` },
        });
      },
    },
  });
  return { adapter: new ReviewArchiveSupabaseAdapter(client), calls };
}
describe('review archive persistence boundary', () => {
  it('reads only active operator findings and preserves an empty queue', async () => {
    const { adapter, calls } = setup();
    expect(await adapter.listActiveFindings()).toEqual([]);
    expect(calls[0]!.pathname).toContain('qa_operational_review_findings');
    expect(calls[0]!.searchParams.get('operational_state')).toBe('eq.ACTIVE');
    expect(calls[0]!.searchParams.get('requires_review')).toBe('eq.true');
  });
  it('excludes closed and archived FIPE decisions', async () => {
    const { adapter, calls } = setup();
    await adapter.listActiveFipeCandidates();
    expect(calls[0]!.searchParams.get('decision')).toBe('eq.PENDING');
    expect(calls[0]!.searchParams.get('operational_state')).toBe('eq.ACTIVE');
  });
  it('retains human identity decisions and canonical MY in paged history', async () => {
    const { adapter, calls } = setup(
      [
        {
          entity_id: 'finding',
          entity_kind: 'FINDING',
          batch_id: 'baseline',
          batch_status: 'APPLIED',
          archived_at: '2026-12-26T01:00:00Z',
          reason: 'QA_PILOT_BASELINE_RESET',
          classification: 'APPROVED',
          original_decision: 'ACCEPT',
          title: 'Old',
          agent: 'MODEL_YEAR',
          brand: 'BAIC',
          model: 'T1',
          version: 'PRO',
          model_year: '2027',
          fingerprint: 'original',
          finding_id: 'finding',
          run_id: 'run',
          job_id: 'job',
          reviews: [{ decision: 'ACCEPT', note: 'Original', at: '2026-12-25T01:00:00Z' }],
          identity_decisions: [
            { decision: 'REJECT', identityKey: 'original-identity', at: '2026-12-25T02:00:00Z' },
          ],
          case_decisions: [],
        },
      ],
      1766,
    );
    const history = await adapter.history(2, 25);
    expect(history.total).toBe(1766);
    expect(history.items[0]!.reviews).toHaveLength(2);
    expect(history.items[0]!.modelYear).toBe(2027);
    expect(history.items[0]!.originalDecision).toBe('ACCEPT');
    expect(calls[0]!.searchParams.get('offset')).toBe('25');
  });
  it('fails closed for an unknown operational state', async () => {
    const { adapter } = setup({ state: 'UNRECOGNIZED', reason: 'fixture' });
    await expect(adapter.state('FINDING', 'finding')).rejects.toThrow(
      'INVALID_REVIEW_OPERATIONAL_STATE',
    );
  });
});
