import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
const mocks = vi.hoisted(() => ({ authorize: vi.fn(), rpc: vi.fn(), revalidate: vi.fn() }));
vi.mock('@/auth/account-tier-server', () => ({ requireFeatureIdentity23C: mocks.authorize }));
vi.mock('@/auth/server-client', () => ({
  createMutableServerClient: async () => ({ rpc: mocks.rpc }),
}));
vi.mock('next/cache', () => ({ revalidatePath: mocks.revalidate }));
import { reviewPriceFindingAction } from '@/app/admin/agents/price-decisions';
import { decideSourceValidityAction } from '@/app/admin/agents/spec-source-validity/actions';
const state = { status: 'idle' as const, message: '' };
const id = '00000000-0000-4000-8000-000000000001';
const form = (input: Record<string, string>) => {
  const f = new FormData();
  for (const [k, v] of Object.entries(input)) f.set(k, v);
  return f;
};
beforeEach(() => {
  vi.clearAllMocks();
  vi.stubEnv('APP_ENV', 'qa');
  mocks.authorize.mockResolvedValue({ profile: { id: 'admin-fixture' } });
  mocks.rpc.mockResolvedValue({ data: { status: 'APPROVED' }, error: null });
});
afterEach(() => vi.unstubAllEnvs());
describe('existing authenticated human decision flows (isolated RPC mocks)', () => {
  it('confirms MY on the same review without publishing', async () => {
    const result = await reviewPriceFindingAction(
      state,
      form({
        findingId: id,
        fingerprint: 'a'.repeat(64),
        decision: 'CONFIRM_MY',
        applicabilityRevision: '2',
        applicabilityHash: 'b'.repeat(64),
        applicableProductId: '1165',
        applicabilitySource: 'https://official.example/model',
        applicabilityExcerpt: 'Preço oficial anunciado de R$ 225.000.',
        confirmApplicability: 'on',
      }),
    );
    expect(result.status).toBe('success');
    expect(mocks.rpc).toHaveBeenCalledExactlyOnceWith(
      'qa_confirm_price_my',
      expect.objectContaining({ p_finding: id, p_revision: 2, p_product: 1165 }),
    );
    expect(mocks.rpc).not.toHaveBeenCalledWith('s28_decide_price_finding', expect.anything());
  });
  it('requires explicit MY attestation and evidence before calling the confirmation RPC', async () => {
    expect(
      (
        await reviewPriceFindingAction(
          state,
          form({ findingId: id, fingerprint: 'a'.repeat(64), decision: 'CONFIRM_MY' }),
        )
      ).status,
    ).toBe('error');
    expect(mocks.rpc).not.toHaveBeenCalled();
  });
  it('leaves the validity date and amount to the database', async () => {
    const f = form({
      findingId: id,
      fingerprint: 'a'.repeat(64),
      decision: 'ACCEPT',
      amount: '1.00',
    });
    expect((await reviewPriceFindingAction(state, f)).status).toBe('success');
    expect(mocks.rpc.mock.calls[0]?.[1]).toMatchObject({ p_starts_on: null });
    f.set('startsOn', '2026-12-12');
    expect((await reviewPriceFindingAction(state, f)).status).toBe('success');
    expect(mocks.rpc).toHaveBeenLastCalledWith('s28_decide_price_finding', {
      p_finding: id,
      p_fingerprint: 'a'.repeat(64),
      p_expected_review: null,
      p_decision: 'ACCEPT',
      p_starts_on: null,
    });
  });
  it.each(['REJECT', 'DEFER'])('records %s with no publication date', async (decision) => {
    expect(
      (
        await reviewPriceFindingAction(
          state,
          form({ findingId: id, fingerprint: 'b'.repeat(64), decision }),
        )
      ).status,
    ).toBe('success');
    expect(mocks.rpc.mock.calls[0]?.[1]).toMatchObject({ p_decision: decision, p_starts_on: null });
  });
  it('rejects a concurrent/stale price decision and revalidates only after success', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { message: 'S28_PRICE_REVIEW_STALE' } });
    const result = await reviewPriceFindingAction(
      state,
      form({
        findingId: id,
        fingerprint: 'a'.repeat(64),
        decision: 'REJECT',
        expectedReviewId: id,
      }),
    );
    expect(result.status).toBe('error');
    expect(result.message).toMatch(/Recarregue/);
    expect(mocks.revalidate).not.toHaveBeenCalled();
  });
  it.each(['APPROVE', 'REJECT'])(
    'source %s delegates to the existing audited RPC and refreshes the same queue',
    async (decision) => {
      expect(
        (
          await decideSourceValidityAction(
            state,
            form({ sourceValidityId: id, fingerprint: 'c'.repeat(64), revision: '1', decision }),
          )
        ).status,
      ).toBe('success');
      expect(mocks.rpc).toHaveBeenCalledWith('s27f_decide_source_validity', {
        p_source_validity: id,
        p_fingerprint: 'c'.repeat(64),
        p_revision: 1,
        p_decision: decision,
      });
      expect(mocks.revalidate).toHaveBeenCalledWith('/admin/agents');
    },
  );
  it('keeps a stale source decision blocked and preserves the revision fingerprint', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { message: 'S27F_STALE_SOURCE_REVIEW' } });
    expect(
      (
        await decideSourceValidityAction(
          state,
          form({
            sourceValidityId: id,
            fingerprint: 'c'.repeat(64),
            revision: '2',
            decision: 'REJECT',
          }),
        )
      ).status,
    ).toBe('error');
    expect(mocks.revalidate).not.toHaveBeenCalled();
  });
  it('does not reach either decision RPC when authorization fails', async () => {
    mocks.authorize.mockRejectedValue(Error('not-authorized'));
    await expect(
      reviewPriceFindingAction(
        state,
        form({ findingId: id, fingerprint: 'a'.repeat(64), decision: 'REJECT' }),
      ),
    ).rejects.toThrow('not-authorized');
    await expect(
      decideSourceValidityAction(
        state,
        form({
          sourceValidityId: id,
          fingerprint: 'c'.repeat(64),
          revision: '1',
          decision: 'REJECT',
        }),
      ),
    ).rejects.toThrow('not-authorized');
    expect(mocks.rpc).not.toHaveBeenCalled();
  });
  it('does not enable either write path in Production', async () => {
    vi.stubEnv('APP_ENV', 'production');
    expect((await reviewPriceFindingAction(state, new FormData())).status).toBe('error');
    expect((await decideSourceValidityAction(state, new FormData())).status).toBe('error');
    expect(mocks.rpc).not.toHaveBeenCalled();
  });
});
