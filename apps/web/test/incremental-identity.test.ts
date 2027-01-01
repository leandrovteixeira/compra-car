import { beforeEach, describe, expect, it, vi } from 'vitest';
import { POST } from '../src/app/api/admin/identities/route';
const mocks = vi.hoisted(() => ({ register: vi.fn(), authorize: vi.fn() }));
vi.mock('@/auth/account-tier-server', () => ({
  requireFeatureIdentity23C: () => mocks.authorize(),
}));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: () => ({}) }));
vi.mock('@/server/admin-catalog-brands', () => ({
  loadExistingCatalogBrands: async () => ['GWM', 'BAIC', 'KIA'],
}));
vi.mock('next/cache', () => ({ revalidatePath: vi.fn() }));
vi.mock('@compra-car/adapter-supabase', () => ({
  CanonicalIdentitySupabaseAdapter: class {
    register = mocks.register;
  },
  MmvResolutionError: class extends Error {
    code = 'MMV_REQUEST_FAILED';
  },
}));
const commandId = '97000a00-0000-4000-8000-000000000001';
const request = (identity: unknown, extra = {}) =>
  new Request('https://qa.invalid/api/admin/identities', {
    method: 'POST',
    body: JSON.stringify({ identity, commandId, ...extra }),
  });
beforeEach(() => {
  vi.stubEnv('APP_ENV', 'qa');
  mocks.authorize.mockResolvedValue({ profile: { id: 'operator' } });
  mocks.register
    .mockReset()
    .mockResolvedValue({ identityLevel: 'MM', modelId: 'model', mmvId: null });
});
describe('incremental identity without product or publication', () => {
  it.each(['', 'HEV'])(
    'uses the existing canonical transaction for version %s',
    async (version) => {
      const response = await POST(
        request(
          { brand: 'GWM', model: 'Tank 400', version },
          { actorId: 'spoofed', isPublic: true },
        ),
      );
      expect(response.status).toBe(200);
      expect(mocks.register).toHaveBeenCalledWith(
        expect.objectContaining({ brand: 'GWM', model: 'Tank 400', version }),
        'operator',
        commandId,
      );
    },
  );
  it('rejects unknown brands and invalid identifiers before persistence', async () => {
    expect((await POST(request({ brand: 'Typo', model: 'M' }))).status).toBe(400);
    expect(
      (await POST(request({ brand: 'GWM', model: 'M' }, { commandId: 'invalid' }))).status,
    ).toBe(400);
    expect(mocks.register).not.toHaveBeenCalled();
  });
  it('does not expose writes outside QA', async () => {
    vi.stubEnv('APP_ENV', 'production');
    expect((await POST(request({ brand: 'GWM', model: 'M' }))).status).toBe(404);
    expect(mocks.register).not.toHaveBeenCalled();
  });
  it('fails closed on authorization failure', async () => {
    mocks.authorize.mockRejectedValueOnce(Error('FORBIDDEN'));
    expect((await POST(request({ brand: 'GWM', model: 'M' }))).status).toBe(400);
    expect(mocks.register).not.toHaveBeenCalled();
  });
});
