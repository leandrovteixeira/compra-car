import { describe, expect, it, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { ModelYearReuseSupabaseAdapter } from '../src/model-year-reuse-supabase-adapter';

describe('MY runtime context failures', () => {
  it('retains safe permission/read codes without exposing server error details', async () => {
    for (const [code, expected] of [
      ['42501', 'MODEL_YEAR_CONTEXT_PERMISSION_DENIED'],
      ['PGRST202', 'MODEL_YEAR_CONTEXT_READ_FAILED'],
    ]) {
      const client = {
        rpc: vi.fn(async () => ({ data: null, error: { code, message: 'private server detail' } })),
      };
      await expect(
        new ModelYearReuseSupabaseAdapter(client as unknown as SupabaseClient).read('job'),
      ).rejects.toThrow(expected);
    }
  });
  it('fails closed when the active scoped receipt is absent', async () => {
    const client = { rpc: vi.fn(async () => ({ data: null, error: null })) };
    await expect(
      new ModelYearReuseSupabaseAdapter(client as unknown as SupabaseClient).read('job'),
    ).rejects.toThrow('MODEL_YEAR_REUSE_NOT_CURRENT');
  });
});
