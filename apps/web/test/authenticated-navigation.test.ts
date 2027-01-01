import type { AuthProfile } from '@compra-car/adapter-supabase';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

import {
  getAuthenticatedNavigationModel,
  getAvailableContexts,
} from '../src/components/authenticated-navigation-policy';

const source = (path: string) => readFileSync(resolve(__dirname, path), 'utf8');

const sellerProfile: AuthProfile = {
  id: 'seller-id',
  role: 'seller',
  status: 'active',
  fullName: 'Vendedor Teste',
};

const adminProfile: AuthProfile = {
  id: 'admin-id',
  role: 'admin',
  status: 'active',
  fullName: 'Administrador Teste',
};

describe('authenticated navigation', () => {
  it('shows the seller area without an admin link for an active seller', () => {
    const navigation = getAuthenticatedNavigationModel(sellerProfile, 'seller');

    expect(navigation.areaLabel).toBe('Área do vendedor');
    expect(navigation.roleLabel).toBe('Vendedor');
    expect(navigation.localLinks).toEqual([
      { href: '/ver-modelo', label: 'Ver Modelo' },
      { href: '/', label: 'Comparar Modelos' },
    ]);
  });

  it('shows the admin link in the seller area for an active admin', () => {
    const navigation = getAuthenticatedNavigationModel(adminProfile, 'seller');

    expect(navigation.localLinks).toEqual([
      { href: '/ver-modelo', label: 'Ver Modelo' },
      { href: '/', label: 'Comparar Modelos' },
    ]);
    expect(navigation.roleLabel).toBe('Administrador');
  });

  it('keeps seller access available in the admin area', () => {
    const navigation = getAuthenticatedNavigationModel(adminProfile, 'admin');

    expect(navigation.areaLabel).toBe('Área administrativa');
    expect(navigation.localLinks).toEqual([]);
  });

  it('ignores user metadata when deciding whether to show the admin link', () => {
    const profileWithUntrustedMetadata = {
      ...sellerProfile,
      user_metadata: { role: 'admin' },
    };

    expect(
      getAuthenticatedNavigationModel(profileWithUntrustedMetadata, 'seller').localLinks,
    ).toEqual([
      { href: '/ver-modelo', label: 'Ver Modelo' },
      { href: '/', label: 'Comparar Modelos' },
    ]);
  });

  it('uses the shared component in both layouts and binds the existing logout action', () => {
    const componentSource = readFileSync(
      resolve(__dirname, '../src/components/authenticated-navigation.tsx'),
      'utf8',
    );
    const sellerLayoutSource = readFileSync(
      resolve(__dirname, '../src/app/(seller)/layout.tsx'),
      'utf8',
    );
    const adminLayoutSource = readFileSync(
      resolve(__dirname, '../src/app/admin/layout.tsx'),
      'utf8',
    );
    const logoutControlSource = readFileSync(
      resolve(__dirname, '../src/components/logout-control.tsx'),
      'utf8',
    );

    expect(componentSource).toContain("import { logout } from '../app/actions/auth'");
    expect(componentSource).toContain('logoutAction={logout}');
    expect(logoutControlSource).toContain("import { logout } from '../app/actions/auth'");
    expect(logoutControlSource).toContain('action={logout}');
    expect(logoutControlSource).toContain('Sair');
    expect(sellerLayoutSource).toContain('<AdminSidebar');
    expect(sellerLayoutSource).toContain('getAccountTier()');
    expect(sellerLayoutSource).toContain('logoutAction={logout}');
    expect(adminLayoutSource).toContain('profile={profile}');
  });

  it('keeps context authorization in the trusted profile and exposes shared shell controls', () => {
    const switcher = source('../src/components/context-switcher.tsx');
    const topbar = source('../src/components/application-topbar.tsx');
    const userMenu = source('../src/components/user-menu.tsx');

    expect(getAvailableContexts(sellerProfile)).toEqual([
      { area: 'seller', href: '/', label: 'Vendedor' },
    ]);
    expect(getAvailableContexts(adminProfile)).toEqual([
      { area: 'admin', href: '/admin', label: 'Administração' },
      { area: 'seller', href: '/', label: 'Vendedor' },
    ]);
    expect(switcher).toContain('getAvailableContexts(profile)');
    expect(switcher).toContain("aria-current={context.area === area ? 'page' : undefined}");
    expect(topbar).toContain('<BrandSlot');
    expect(topbar).toContain('ml-auto');
    expect(topbar).toContain('<UserMenu');
    expect(userMenu).toContain('getAccountMenuItems');
    expect(userMenu).toContain('<LogoutControl');
  });

  it('uses an explicit narrow-width grid without positioning Mais over the context switcher', () => {
    const topbar = source('../src/components/application-topbar.tsx');
    const navigation = source('../src/components/authenticated-navigation.tsx');
    const brand = source('../src/components/brand-slot.tsx');
    const switcher = source('../src/components/context-switcher.tsx');

    expect(topbar).toContain('flex h-full w-full max-w-[100rem]');
    expect(topbar).toContain('gap-2 px-3 sm:gap-4');
    expect(topbar).toContain('ml-auto');
    expect(brand).toContain('touch-target inline-flex h-8 shrink-0');
    expect(switcher).toContain('shrink-0');
    expect(switcher).toContain('min-[23rem]:px-2');
    expect(navigation).toContain('<ApplicationTopbar');
    const sidebar = source('../src/components/admin/admin-sidebar.tsx');
    expect(sidebar).toContain('<MobileNavigation');
    expect(sidebar).toContain('getSidebarNavigation(tier)');
    expect(sidebar).toContain('<UserMenu');
    expect(navigation).not.toMatch(/<summary[^>]*absolute/s);
  });
});
