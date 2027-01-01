import { beforeEach, describe, expect, it, vi } from 'vitest';
const mocks = vi.hoisted(() => ({ role: vi.fn(), request: vi.fn(), read: vi.fn() }));
vi.mock('@/auth/authorization', () => ({ requireRole: mocks.role }));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: () => ({}) }));
vi.mock('@compra-car/adapter-supabase', () => ({
  requestFipeInvestigation: mocks.request,
  readFipeInvestigation: mocks.read,
}));
import {
  investigateProductFipe,
  productFipeInvestigationStatus,
} from '../src/app/admin/products/fipe-investigation';
beforeEach(() => {
  vi.clearAllMocks();
  mocks.role.mockResolvedValue({ profile: { id: 'operator' } });
});
describe('FIPE code is a request through the adapter', () => {
  it('preserves optional operator official evidence without asserting a lookup', async () => {
    mocks.request.mockResolvedValue({ jobId: 'job', status: 'QUEUED' });
    await investigateProductFipe(
      '1173',
      '096018-7',
      'GWM Ora 05 / MY2027 Elétrico / dezembro 2026',
    );
    expect(mocks.request).toHaveBeenCalledWith(
      {},
      expect.objectContaining({
        officialReference: 'GWM Ora 05 / MY2027 Elétrico / dezembro 2026',
      }),
    );
  });
  it('passes original code and authenticated operator without mapping', async () => {
    mocks.request.mockResolvedValue({ jobId: 'job', status: 'QUEUED' });
    expect(await investigateProductFipe('1173', '96018-7')).toEqual({ ok: true, requestId: 'job' });
    expect(mocks.role).toHaveBeenCalledWith('admin');
    expect(mocks.request).toHaveBeenCalledWith(
      {},
      { productId: '1173', code: '96018-7', actorId: 'operator' },
    );
  });
  it.each(['', '096018', '096018-77', 'abc', '096018-7;drop'])(
    'rejects invalid input %s',
    async (code) => {
      expect((await investigateProductFipe('1173', code)).ok).toBe(false);
      expect(mocks.request).not.toHaveBeenCalled();
    },
  );
  it('sanitizes persistence errors', async () => {
    mocks.request.mockRejectedValue(new Error('private database detail'));
    expect(await investigateProductFipe('1173', '096018-7')).toEqual({
      ok: false,
      message: 'Não foi possível solicitar a investigação agora. Tente novamente.',
    });
  });
  it('keeps the existing lookup actionable with a durable request and no materialized job', async () => {
    mocks.request.mockResolvedValue({ requestId: 'intent', jobId: null, status: 'INVESTIGATING' });
    expect(await investigateProductFipe('1173', '096018-7')).toEqual({
      ok: true,
      requestId: 'intent',
    });
  });
  it('requires admin before status lookup', async () => {
    mocks.role.mockRejectedValue(new Error('FORBIDDEN'));
    await expect(
      productFipeInvestigationStatus('7b3c1447-37a0-4992-bbbe-8c51e49efcdd'),
    ).rejects.toThrow('FORBIDDEN');
    expect(mocks.read).not.toHaveBeenCalled();
  });
});
