import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import { CanonicalMmvSupabaseAdapter } from '../src/canonical-mmv-supabase-adapter';
describe('progressive identity reader', () => {
  it('keeps model-only rows out of operational MMV reads and accepts administrative provenance', async () => {
    const db = createClient('https://fixture.test', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async (input) => {
          const url = new URL(String(input));
          expect(url.searchParams.get('official_version_label')).toBe('not.is.null');
          return Response.json(
            url.searchParams.get('offset') === '0'
              ? [
                  {
                    id: 'canonical',
                    market: 'BR',
                    identity_key: 'identity',
                    brand: 'GWM',
                    model: 'Future model',
                    official_version_label: 'EX',
                    status: 'ACTIVE',
                    visibility: 'PRIVATE',
                    source_finding_id: null,
                    last_confirmed_finding_id: null,
                    created_at: '2026-12-27',
                    updated_at: '2026-12-27',
                  },
                ]
              : [],
          );
        },
      },
    });
    expect((await new CanonicalMmvSupabaseAdapter(db).listCanonicalMmvs())[0]).toMatchObject({
      sourceFindingId: null,
      lastConfirmedFindingId: null,
    });
  });
});
