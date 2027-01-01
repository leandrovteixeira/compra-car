import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

import { adminNavigationItems } from '../src/components/admin/admin-navigation';

function source(relativePath: string) {
  return readFileSync(resolve(__dirname, relativePath), 'utf8');
}

describe('admin foundation', () => {
  it('keeps server-side admin authorization at the persistent layout boundary', () => {
    const layout = source('../src/app/admin/layout.tsx');

    expect(layout).toContain('await requireActiveProfile()');
    expect(layout).toContain('await getAccountTier()');
    expect(layout).toContain('<AdminShell');
    expect(layout).not.toContain('user_metadata');
  });

  it('publishes active admin modules from one navigation definition', () => {
    const leaves = adminNavigationItems.flatMap((item) => item.children ?? [item]);
    expect(leaves.filter((item) => item.status === 'active').map((item) => item.href)).toEqual([
      '/admin',
      '/admin/products',
      '/admin/ver-ficha-tecnica',
      '/admin/comparar-modelos',
      '/admin/comparar-especificacoes',
      '/admin/prices',
      '/admin/prices/list',
      '/admin/prices/input',
      '/admin/prices/policies/input',
      '/admin/prices/policies/current',
      '/admin/news',
      '/admin/agents',
      '/admin/agents/inbox',
      '/admin/agents/flight-control',
      '/admin/users',
      '/admin/imports',
    ]);
  });

  it('marks future modules as unavailable', () => {
    const plannedLabels = adminNavigationItems
      .filter((item) => item.status === 'planned')
      .map((item) => item.label);
    const navigation = source('../src/components/admin/admin-nav.tsx');

    expect(plannedLabels).toEqual(['Educação', 'Chat', 'Conta']);
    expect(navigation).toContain('aria-disabled="true"');
    expect(navigation).toContain('Em breve');
  });

  it('loads administrative users through the authorized server operation', () => {
    const page = source('../src/app/admin/users/page.tsx');

    expect(page).toContain('await loadAdminUsers()');
    expect(page).toContain('<AdminUserList users={users}');
    expect(page).not.toContain("'use client'");
    expect(page).not.toContain('createClient');
    expect(page).not.toContain('auth.admin');
  });

  it('keeps the sidebar contextual and moves account controls to the shared topbar', () => {
    const shell = source('../src/components/admin/admin-shell.tsx');

    expect(shell).toContain('<AdminSidebar');
    expect(source('../src/components/admin/admin-sidebar.tsx')).toContain(
      'getSidebarNavigation(tier)',
    );
    expect(shell).not.toContain('Painel administrativo');
    expect(shell).not.toContain('AdminAccount');
    expect(shell).not.toContain('overflow-y-auto');
  });

  it('loads products only after explicit admin authorization and links to creation', () => {
    const page = source('../src/app/admin/products/page.tsx');

    expect(page.indexOf("await requireFeatureWrite23C('vehicle-administration')")).toBeLessThan(
      page.indexOf('loadAdminProducts('),
    );
    expect(page).toContain('title="Cadastro de Modelos"');
    expect(source('../src/components/admin/admin-product-list.tsx')).toContain('NOVO VEÍCULO');
    expect(page).toContain("params.new === '1'");
    expect(page).toContain('<AdminProductList');
    expect(page).toContain('products={result.data}');
    expect(page).toContain('Nenhum veículo cadastrado');
    expect(page).toContain('<AdminProductError');
    expect(page).not.toContain("'use client'");
    expect(page).not.toContain('createClient');
    expect(page).not.toContain('supabase');
  });

  it('exposes edit and duplication while keeping deletion unavailable in the list', () => {
    const list = source('../src/components/admin/admin-product-list.tsx');

    expect(list).toContain('Editar');
    expect(list).not.toContain('Excluir');
    expect(list).toContain('Duplicar');
    expect(list).toContain('<Link');
  });

  it('protects the creation route and exposes the reusable seven-field form', () => {
    const page = source('../src/app/admin/products/new/page.tsx');
    const form = source('../src/components/admin/admin-product-form.tsx');

    expect(page).toContain("await requireFeatureWrite23C('vehicle-administration')");
    expect(page).toContain("redirect('/admin/products?new=1')");
    expect(page.indexOf("await requireFeatureWrite23C('vehicle-administration')")).toBeLessThan(
      page.indexOf('redirect('),
    );
    for (const field of [
      'name="brand"',
      'name="model"',
      'name="version"',
      'name="modelYear"',
      'name="isActive"',
      'name="isPublic"',
    ]) {
      expect(form).toContain(field);
    }
    expect(form).not.toContain('name="productionYear"');
    expect(form).toContain('Veículo cadastrado com sucesso.');
    expect(form).toContain('Cadastrar equipamentos');
    expect(form).toContain('Editar veículo');
    expect(form.match(/disabled/g)?.length).toBeGreaterThanOrEqual(2);
    expect(form).toContain('href={`/admin/products/${productId}/specs`}');
    expect(form).toContain('href={`/admin/products/${productId}/edit`}');
    expect(form).not.toContain('supabase');
    expect(form).not.toContain('createClient');
  });
});
