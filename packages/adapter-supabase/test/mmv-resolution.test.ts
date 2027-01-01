import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import {
  MmvResolutionError,
  MmvResolutionSupabaseAdapter,
} from '../src/mmv-resolution-supabase-adapter';

describe('MMV resolution persistence boundary', () => {
  it('maps the exact inactive-review guard to a safe actionable conflict', async () => {
    const db = createClient('https://fixture.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async () =>
          Response.json(
            { message: 'REVIEW_ITEM_ARCHIVED_OR_SUPERSEDED', code: '55000' },
            { status: 400 },
          ),
      },
    });
    await expect(
      new MmvResolutionSupabaseAdapter(db).context('finding', null, 'operator'),
    ).rejects.toEqual(new MmvResolutionError('MMV_REVIEW_NOT_ACTIVE'));
  });
  it('uses the current-context and canonical search RPCs with an authenticated operator scope', async () => {
    const calls: { path: string; body: Record<string, unknown> }[] = [];
    const db = createClient('https://fixture.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async (input, init) => {
          calls.push({
            path: new URL(String(input)).pathname,
            body: JSON.parse(String(init!.body)),
          });
          return Response.json({ contextToken: 'current' });
        },
      },
    });
    const adapter = new MmvResolutionSupabaseAdapter(db);
    await adapter.context('finding', null, 'operator');
    await adapter.search(
      'finding',
      null,
      'operator',
      {
        brand: 'GWM',
        model: 'Ora 5',
        version: 'BEV58',
        propulsion: null,
        powertrain: null,
        bodyStyle: null,
      },
      'BEV58',
    );
    expect(calls[0]!.path).toContain('/rpc/qa_mmv_resolution_context');
    expect(calls[0]!.body).toMatchObject({ p_actor: 'operator', p_finding: 'finding' });
    expect(calls[1]!.path).toContain('/rpc/qa_mmv_resolution_search');
    expect(calls[1]!.body.p_query).toBe('BEV58');
  });
  it('returns only safe error codes, never raw SQL or connection content', async () => {
    const db = createClient('https://fixture.test', 'fixture-only', {
      auth: { persistSession: false },
      global: {
        fetch: async () =>
          Response.json(
            { message: 'MMV_REVIEW_STALE SQL contains private connection detail', code: '40001' },
            { status: 409 },
          ),
      },
    });
    const adapter = new MmvResolutionSupabaseAdapter(db);
    await expect(adapter.context('finding', null, 'operator')).rejects.toEqual(
      new MmvResolutionError('MMV_REVIEW_STALE'),
    );
  });
});
