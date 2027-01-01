import { afterEach, describe, expect, it, vi } from 'vitest';

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.resetModules();
});

describe('administrative facts carry the same immutable authority as operational clients', () => {
  it('pins the explicit epoch before an authorized RPC, without authority discovery or adoption', async () => {
    vi.resetModules();
    vi.stubEnv('BOOTSY_PLANNER_AUTHORITY', 'V2');
    vi.stubEnv('BOOTSY_PLANNER_EPOCH', '3');
    vi.stubEnv('BOOTSY_PLANNER_REQUIRE_EXPLICIT', 'true');
    const calls: Headers[] = [];
    vi.stubGlobal(
      'fetch',
      vi.fn(async (_url: unknown, init: RequestInit) => {
        calls.push(new Headers(init.headers));
        return Response.json({ captured: true });
      }),
    );
    const { createAdminUserSupabaseClient } = await import('../src/admin-user-supabase-adapter');
    const config = {
      url: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
      serverKey: 'isolated-fixture-key',
    };
    await createAdminUserSupabaseClient(config).rpc('qa_register_incremental_identity', {});
    vi.stubEnv('BOOTSY_PLANNER_AUTHORITY', 'V1');
    vi.stubEnv('BOOTSY_PLANNER_EPOCH', '5');
    await createAdminUserSupabaseClient(config).rpc('qa_register_incremental_identity', {});
    expect(calls).toHaveLength(2);
    for (const h of calls) {
      expect(h.get('x-bootsy-authority')).toBe('V2');
      expect(h.get('x-bootsy-epoch')).toBe('3');
      expect(h.get('x-bootsy-protocol')).toBe('PLANNER_AUTHORITY_V1');
    }
  });
});
