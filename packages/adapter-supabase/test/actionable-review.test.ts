import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import { ActionableReviewSupabaseAdapter } from '../src/actionable-review-supabase';

describe('actionable review persistence boundary', () => {
  it('batches readiness without writes or provider dispatch', async () => {
    const batches: { items: { id: string; kind: string }[] }[] = [];
    const client = createClient('https://qa.example.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async (_url, init) => {
          const body = JSON.parse(String(init?.body));
          batches.push(body);
          return new Response(
            JSON.stringify(
              body.items.map((item: { id: string; kind: string }) => ({
                ...item,
                contract: {
                  revision: 'ACTIONABLE_REVIEW_V1',
                  status: 'INVESTIGATING',
                  actions: [],
                  reason: 'EVIDENCE_REQUIRED',
                },
              })),
            ),
            { headers: { 'Content-Type': 'application/json' } },
          );
        },
      },
    });
    const map = await new ActionableReviewSupabaseAdapter(client).resolve(
      Array.from({ length: 205 }, (_, i) => ({ kind: 'FINDING', id: String(i) })),
    );
    expect(batches.map((b) => b.items.length)).toEqual([100, 100, 5]);
    expect(map.get('FINDING:204')?.status).toBe('INVESTIGATING');
  });
  it('preserves discoverability and bounded pagination for investigations', async () => {
    let requested: URL | undefined;
    const client = createClient('https://qa.example.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async (url) => {
          requested = new URL(String(url));
          return new Response('[]', {
            headers: { 'Content-Type': 'application/json', 'Content-Range': '0-0/38' },
          });
        },
      },
    });
    const adapter = new ActionableReviewSupabaseAdapter(client);
    expect((await adapter.investigations(2)).total).toBe(38);
    expect(requested?.pathname).toContain('qa_review_investigations');
    expect(requested?.searchParams.get('offset')).toBe('25');
    await expect(adapter.investigations(0)).rejects.toThrow('INVALID_INVESTIGATION_PAGINATION');
  });
  it('fails closed on an unavailable contract', async () => {
    const client = createClient('https://qa.example.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async () => new Response('{}', { headers: { 'Content-Type': 'application/json' } }),
      },
    });
    await expect(
      new ActionableReviewSupabaseAdapter(client).resolve([{ kind: 'FINDING', id: 'x' }]),
    ).rejects.toThrow('REVIEW_ACTIONABILITY_UNAVAILABLE');
  });
});
