import { beforeEach, describe, expect, it, vi } from 'vitest';
import { GET, POST } from '../src/app/api/admin/agents/mmv-resolution/route';
import { MmvResolutionError } from '@compra-car/adapter-supabase';

const mocks = vi.hoisted(() => ({
  context: vi.fn(),
  search: vi.fn(),
  commit: vi.fn(),
  refresh: vi.fn(),
}));
vi.mock('@/auth/account-tier-server', () => ({
  requireFeatureIdentity23C: async () => ({ profile: { id: 'operator-from-session' } }),
}));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: () => ({}) }));
vi.mock('next/cache', () => ({ revalidatePath: mocks.refresh }));
vi.mock('@compra-car/adapter-supabase', () => ({
  MmvResolutionError: class extends Error {
    constructor(readonly code: string) {
      super(code);
    }
  },
  MmvResolutionSupabaseAdapter: class {
    context = mocks.context;
    search = mocks.search;
    commit = mocks.commit;
  },
}));
const fid = '43003708-0fac-45e5-8402-6c43d9d916aa';
const identity = {
  brand: 'GWM',
  model: 'Ora 5',
  version: 'BEV58',
  powertrain: null,
  propulsion: null,
  bodyStyle: null,
};
const command = {
  action: 'CREATE',
  identity,
  contextToken: 'token',
  findingFingerprint: 'fingerprint',
  idempotencyKey: '00000000-0000-4000-8000-000000000001',
  evidenceIds: [],
  confirmed: true,
  distinctConfirmed: true,
  sameProductConfirmed: false,
  reference: null,
  note: 'Identity confirmed by the authenticated operator from actual references.',
};
describe('QA MMV resolution endpoint', () => {
  beforeEach(() => {
    vi.stubEnv('APP_ENV', 'qa');
    vi.clearAllMocks();
  });
  it('loads live context using session identity, never a caller-supplied actor', async () => {
    mocks.context.mockResolvedValue({ contextToken: 'live' });
    const response = await GET(
      new Request(`https://qa.test/api/admin/agents/mmv-resolution?findingId=${fid}&actor=forged`),
    );
    expect(response.status).toBe(200);
    expect(mocks.context).toHaveBeenCalledWith(fid, null, 'operator-from-session');
    expect(response.headers.get('cache-control')).toBe('no-store');
  });
  it('returns an actionable 409 for a review resolved in another tab without claiming a decision type', async () => {
    mocks.commit.mockRejectedValueOnce(new MmvResolutionError('MMV_REVIEW_NOT_ACTIVE'));
    const response = await POST(
      new Request('https://qa.test/api/admin/agents/mmv-resolution', {
        method: 'POST',
        headers: {
          origin: 'https://compra-carqa.up.railway.app',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ findingId: fid, command }),
      }),
    );
    expect(response.status).toBe(409);
    expect(await response.json()).toEqual({
      code: 'MMV_REVIEW_NOT_ACTIVE',
      error: 'Esta revisão não está mais ativa. Atualize a fila para conferir seu estado atual.',
    });
    expect(mocks.refresh).not.toHaveBeenCalled();
  });
  it('consults the canonical repository for each debounced query', async () => {
    mocks.search.mockResolvedValue({ status: 'NONE', matches: [] });
    const query = new URLSearchParams({
      findingId: fid,
      identity: JSON.stringify(identity),
      q: 'BEV58',
    });
    await GET(new Request(`https://qa.test/api/admin/agents/mmv-resolution?${query}`));
    expect(mocks.search).toHaveBeenCalledWith(
      fid,
      null,
      'operator-from-session',
      identity,
      'BEV58',
    );
  });
  it('applies only the validated command through the adapter and invalidates UI caches', async () => {
    mocks.commit.mockResolvedValue({
      decisionId: 'receipt',
      mmvId: 'canonical',
      productId: '1173',
    });
    const response = await POST(
      new Request('https://qa.test/api/admin/agents/mmv-resolution', {
        method: 'POST',
        headers: {
          origin: 'https://compra-carqa.up.railway.app',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ findingId: fid, actorId: 'forged', command }),
      }),
    );
    expect(response.status).toBe(200);
    expect(mocks.commit).toHaveBeenCalledWith(
      fid,
      null,
      'operator-from-session',
      expect.objectContaining({ action: 'CREATE', identity }),
    );
    expect(mocks.refresh).toHaveBeenCalledWith('/admin/agents');
  });
  it('refuses cross-origin writes, alternate decisions and production', async () => {
    const request = (origin: string, action: string) =>
      new Request('https://qa.test/api/admin/agents/mmv-resolution', {
        method: 'POST',
        headers: { origin, 'Content-Type': 'application/json' },
        body: JSON.stringify({ findingId: fid, command: { ...command, action } }),
      });
    expect((await POST(request('https://other.test', 'CREATE'))).status).toBe(403);
    mocks.commit.mockResolvedValueOnce({ action: 'REJECT' });
    expect((await POST(request('https://compra-carqa.up.railway.app', 'REJECT'))).status).toBe(200);
    mocks.commit.mockClear();
    expect((await POST(request('https://compra-carqa.up.railway.app', 'DEFER'))).status).toBe(400);
    vi.stubEnv('APP_ENV', 'production');
    expect((await POST(request('https://compra-carqa.up.railway.app', 'CREATE'))).status).toBe(404);
    expect(mocks.commit).not.toHaveBeenCalled();
  });
  it('accepts the fixed public QA origin behind Railway but never trusts forwarded headers', async () => {
    const request = (origin?: string, extra = {}) =>
      new Request('http://web.railway.internal:8080/api/admin/agents/mmv-resolution', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', ...extra, ...(origin ? { origin } : {}) },
        body: JSON.stringify({ findingId: fid, command }),
      });
    mocks.commit.mockResolvedValue({ action: 'CREATE' });
    expect((await POST(request('https://compra-carqa.up.railway.app'))).status).toBe(200);
    mocks.commit.mockClear();
    expect(
      (
        await POST(
          request('https://evil.test', {
            'x-forwarded-host': 'compra-carqa.up.railway.app',
            'x-forwarded-proto': 'https',
          }),
        )
      ).status,
    ).toBe(403);
    expect((await POST(request(undefined, { host: 'compra-carqa.up.railway.app' }))).status).toBe(
      403,
    );
    expect(
      (
        await POST(
          request('https://compra-carqa.up.railway.app', { 'sec-fetch-site': 'cross-site' }),
        )
      ).status,
    ).toBe(403);
    expect(mocks.commit).not.toHaveBeenCalled();
  });
});
