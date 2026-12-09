import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { requireRole } from '@/auth/authorization';

import { GET, POST } from './route';

vi.mock('@/auth/authorization', () => ({ requireRole: vi.fn() }));

const projectUrl = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
const origin = 'https://compra-carqa.up.railway.app';
const path = '/admin/agents/baseline-confirmation';
const operator = 'ec3c98e1-7f24-4710-9dbb-58872cee44dd';
const reference = 'BOOTSY-S28A-QA-20261209-R1-7e34c429';

function request(requestOrigin = origin, pkg = reference) {
  return new Request(origin + path, {
    method: 'POST',
    headers: { origin: requestOrigin },
    body: new URLSearchParams({ package: pkg, actorId: 'untrusted-browser-input' }),
  });
}

describe('QA baseline confirmation', () => {
  beforeEach(() => {
    vi.stubEnv('APP_ENV', 'qa');
    vi.stubEnv('SUPABASE_URL', projectUrl);
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', projectUrl);
    vi.mocked(requireRole).mockResolvedValue({
      user: { id: operator },
      profile: { id: operator, role: 'admin', status: 'active', fullName: null },
    } as Awaited<ReturnType<typeof requireRole>>);
    vi.spyOn(console, 'info').mockImplementation(() => undefined);
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    vi.restoreAllMocks();
    vi.clearAllMocks();
  });

  it('only records a confirmation from the authenticated QA operator on POST', async () => {
    expect((await GET()).status).toBe(200);
    expect(console.info).not.toHaveBeenCalled();
    expect((await POST(request())).status).toBe(200);
    expect(requireRole).toHaveBeenCalledWith('admin');
    expect(console.info).toHaveBeenCalledWith(expect.stringContaining(`"actorId":"${operator}"`));
    expect(console.info).not.toHaveBeenCalledWith(
      expect.stringContaining('untrusted-browser-input'),
    );
  });

  it('rejects another origin or package without recording approval', async () => {
    expect((await POST(request('https://example.com'))).status).toBe(403);
    expect((await POST(request(origin, 'another-package'))).status).toBe(400);
    expect(console.info).not.toHaveBeenCalled();
  });

  it('rejects a different signed-in Admin and disables the route outside QA', async () => {
    vi.mocked(requireRole).mockResolvedValueOnce({
      user: { id: 'another-admin' },
      profile: { id: 'another-admin', role: 'admin', status: 'active', fullName: null },
    } as Awaited<ReturnType<typeof requireRole>>);
    expect((await POST(request())).status).toBe(403);
    vi.stubEnv('APP_ENV', 'production');
    expect((await GET()).status).toBe(404);
    expect((await POST(request())).status).toBe(404);
    expect(console.info).not.toHaveBeenCalled();
  });
});
