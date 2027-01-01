import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import type { AuthProfile } from '@compra-car/adapter-supabase';

import { canAccessArea, hasRole } from '../src/auth/access-control';

function profile(role: 'seller' | 'admin', status: 'active' | 'disabled' = 'active'): AuthProfile {
  return { role, status } as unknown as AuthProfile;
}

describe('seller MVP access boundaries', () => {
  it('allows seller access to Seller but not Admin', () => {
    expect(hasRole(profile('seller'), 'seller')).toBe(true);
    expect(hasRole(profile('seller'), 'admin')).toBe(false);
    expect(canAccessArea(profile('seller'), 'seller')).toBe(true);
    expect(canAccessArea(profile('seller'), 'admin')).toBe(false);
  });

  it('allows Admin to enter both areas', () => {
    expect(hasRole(profile('admin'), 'seller')).toBe(true);
    expect(hasRole(profile('admin'), 'admin')).toBe(true);
  });

  it('denies inactive profiles', () => {
    expect(canAccessArea(profile('seller', 'disabled'), 'seller')).toBe(false);
  });

  it('requires an active profile and verifies feature grants before catalog access', () => {
    const layout = readFileSync(resolve(__dirname, '../src/app/admin/layout.tsx'), 'utf8');
    expect(layout).toContain('requireActiveProfile()');
    expect(layout).toContain('getAccountTier()');
    const catalog = readFileSync(resolve(__dirname, '../src/app/admin/products/page.tsx'), 'utf8');
    expect(catalog).toContain("await requireFeatureWrite23C('vehicle-administration')");
    expect(catalog.indexOf('requireFeatureWrite23C(')).toBeLessThan(
      catalog.indexOf('loadAdminProducts('),
    );
  });
});
