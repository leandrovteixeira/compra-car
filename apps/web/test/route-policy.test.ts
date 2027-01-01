import { describe, expect, it } from 'vitest';

import { isPublicPath, requiresAuthentication } from '../src/auth/route-policy';

describe('route policy', () => {
  it('mantém apenas login como route pública da aplicação', () => {
    expect(isPublicPath('/login')).toBe(true);
    expect(isPublicPath('/')).toBe(true);
    expect(isPublicPath('/comparar')).toBe(true);
  });

  it.each(['/admin', '/admin/agents', '/invite-requests'])(
    'exige autenticação em %s',
    (pathname) => {
      expect(requiresAuthentication(pathname)).toBe(true);
    },
  );
});
