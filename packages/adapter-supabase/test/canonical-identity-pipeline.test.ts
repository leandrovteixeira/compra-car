import { createClient } from '@supabase/supabase-js';
import { describe, expect, it } from 'vitest';
import {
  CanonicalIdentitySupabaseAdapter,
  CanonicalAdministrativeVehicleSupabaseAdapter,
} from '../src/canonical-identity-supabase-adapter';
import { CanonicalMmvSupabaseAdapter } from '../src/canonical-mmv-supabase-adapter';
import { MmvResolutionError } from '../src/mmv-resolution-supabase-adapter';

describe('single canonical persistence service', () => {
  it('registers incremental identities through the restricted service facade without accepting actions or source provenance', async () => {
    const identity = {
      brand: 'GWM',
      model: 'Tank 400',
      version: '',
      powertrain: null,
      propulsion: null,
      bodyStyle: null,
    };
    const db = createClient('https://fixture.test', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async (input, init) => {
          expect(new URL(String(input)).pathname).toBe(
            '/rest/v1/rpc/qa_register_incremental_identity',
          );
          expect(JSON.parse(String(init?.body))).toEqual({
            p_identity: identity,
            p_actor: 'session-actor',
            p_command: 'command',
          });
          return Response.json({ identityLevel: 'MM', modelId: 'model', mmvId: null });
        },
      },
    });
    expect(
      await new CanonicalIdentitySupabaseAdapter(db).register(identity, 'session-actor', 'command'),
    ).toMatchObject({ identityLevel: 'MM', mmvId: null });
  });
  it('uses the same dedupe and atomic product RPC with the authenticated actor and version token', async () => {
    const calls: { path: string; body: Record<string, unknown> }[] = [];
    const db = createClient('https://fixture.test', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async (input, init) => {
          const path = new URL(String(input)).pathname;
          calls.push({ path, body: JSON.parse(String(init?.body ?? '{}')) });
          return Response.json(
            path.endsWith('search')
              ? { level: 'MM', status: 'NONE', matches: [] }
              : { status: 'created', productId: '42' },
          );
        },
      },
    });
    await new CanonicalIdentitySupabaseAdapter(db).search({
      brand: 'GWM',
      model: 'Future model',
      version: '',
      powertrain: null,
      propulsion: null,
      bodyStyle: null,
    });
    const repo = new CanonicalAdministrativeVehicleSupabaseAdapter(db, 'session-actor', {
      commandId: 'request-id',
      contextToken: 'product-version',
      confirmedNew: true,
      targetId: null,
    });
    expect(
      await repo.createAdministrativeVehicle({
        brand: 'GWM',
        model: 'Future model',
        version: 'EX',
        modelYear: 2027,
        isActive: true,
        isPublic: false,
      }),
    ).toEqual({ status: 'created', id: '42' });
    expect(calls.map((c) => c.path)).toEqual([
      '/rest/v1/rpc/qa_canonical_identity_search',
      '/rest/v1/rpc/qa_canonical_product_save',
    ]);
    expect(calls[1]!.body).toMatchObject({
      p_actor: 'session-actor',
      p_token: 'product-version',
      p_command: 'request-id',
    });
  });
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
  it('sanitizes errors from the atomic canonical boundary', async () => {
    const db = createClient('https://fixture.test', 'fixture-key', {
      auth: { persistSession: false },
      global: {
        fetch: async () =>
          Response.json(
            { code: 'P0001', message: 'MMV_REVIEW_STALE private SQL details' },
            { status: 400 },
          ),
      },
    });
    await expect(
      new CanonicalIdentitySupabaseAdapter(db).productContext('1173', 'actor'),
    ).rejects.toEqual(new MmvResolutionError('MMV_REVIEW_STALE'));
  });
});
