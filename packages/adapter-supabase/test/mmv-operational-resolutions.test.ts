import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import { MmvResolutionSupabaseAdapter } from '../src/mmv-resolution-supabase-adapter';
describe('bounded operational MMV resolution reads', () => {
  it('reads independently of the decided finding and batches unique IDs without writes', async () => {
    const calls: string[][] = [];
    const db = createClient('https://fixture.invalid', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async (input, init) => {
          expect(new URL(String(input)).pathname).toBe(
            '/rest/v1/rpc/qa_mmv_operational_resolutions',
          );
          const ids = JSON.parse(String(init?.body)).p_findings as string[];
          calls.push(ids);
          return Response.json(
            ids.map((id) => ({ finding_id: id, scope_key: 'product:1173', status: 'APPROVED' })),
          );
        },
      },
    });
    const adapter = new MmvResolutionSupabaseAdapter(db);
    const ids = Array.from({ length: 201 }, (_, i) => 'finding-' + i);
    expect(await adapter.listOperationalResolutions([...ids, ids[0]!])).toHaveLength(201);
    expect(calls.map((c) => c.length)).toEqual([100, 100, 1]);
    const [a, b] = await Promise.all([
      adapter.listOperationalResolutions(['old']),
      adapter.listOperationalResolutions(['old']),
    ]);
    expect(a).toEqual(b);
  });
  it('does not turn malformed status into a resolved obligation', async () => {
    const db = createClient('https://fixture.invalid', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async () =>
          Response.json([{ finding_id: 'old', scope_key: 'product:1173', status: 'WAITING' }]),
      },
    });
    await expect(
      new MmvResolutionSupabaseAdapter(db).listOperationalResolutions(['old']),
    ).rejects.toThrow('MMV_RESOLUTIONS_UNAVAILABLE');
  });
});
