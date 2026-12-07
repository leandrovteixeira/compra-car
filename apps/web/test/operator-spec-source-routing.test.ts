import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { decideOperatorSpec } from '../src/app/admin/agents/operator-binding-actions';

const { rpc, requireFeatureIdentity23C } = vi.hoisted(() => ({
  rpc: vi.fn(),
  requireFeatureIdentity23C: vi.fn(),
}));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn() }));
vi.mock('@/auth/account-tier-server', () => ({ requireFeatureIdentity23C }));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: () => ({ rpc }) }));

function submit(action: string, valueKind: string) {
  const form = new FormData();
  for (const [key, value] of Object.entries({
    findingId: '00000000-0000-4000-8000-000000000001',
    fingerprint: 'a'.repeat(64),
    targetSpecId: '42',
    numericValue: '1632',
    measurementMethod: 'OEM_CATALOG',
    action,
    valueKind,
  })) form.set(key, value);
  return decideOperatorSpec({ status: 'idle', message: '' }, form);
}

describe('operator review action for document and configurator evidence', () => {
  beforeEach(() => {
    vi.stubEnv('APP_ENV', 'qa');
    rpc.mockReset().mockResolvedValue({ data: { status: 'APPROVED' }, error: null });
    requireFeatureIdentity23C.mockReset().mockResolvedValue({
      profile: { id: '00000000-0000-4000-8000-000000000002' },
    });
  });
  afterEach(() => vi.unstubAllEnvs());

  it('passes the document height with the authenticated operator and numeric shape', async () => {
    expect((await submit('LINK', 'numeric')).status).toBe('success');
    expect(requireFeatureIdentity23C).toHaveBeenCalledWith('agents', 'write');
    expect(rpc).toHaveBeenCalledWith('s27_operator_spec_decision', expect.objectContaining({
      p_action: 'LINK', p_numeric_value: 1632, p_is_present: null,
      p_actor: '00000000-0000-4000-8000-000000000002',
    }));
  });

  it('uses the existing presence shape for the selected configurator scale option', async () => {
    expect((await submit('LINK', 'scale')).status).toBe('success');
    expect(rpc).toHaveBeenCalledWith('s27_operator_spec_decision', expect.objectContaining({
      p_action: 'LINK', p_target_spec: 42, p_numeric_value: null, p_is_present: true,
    }));
  });

  it.each(['LEARN', 'BOTH', 'REJECT'])('preserves the %s action', async action => {
    expect((await submit(action, 'numeric')).status).toBe('success');
    expect(rpc.mock.calls[0]?.[1]).toMatchObject({ p_action: action });
  });

  it('rejects review calls outside QA before consulting the privileged client', async () => {
    vi.stubEnv('APP_ENV', 'production');
    expect((await submit('LINK', 'numeric')).status).toBe('error');
    expect(rpc).not.toHaveBeenCalled();
  });
});
