import 'server-only';

import { LegacySupabaseAdapter } from '@compra-car/adapter-supabase';
import type { CreateAdministrativeVehicleActionStateDto } from '@compra-car/contracts';
import { revalidatePath } from 'next/cache';

import {
  executeAdminProductCreation as executeCreation,
  type CreateAdminProductDependencies,
} from '@/application/admin/create-admin-product';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { loadExistingCatalogBrands } from '@/server/admin-catalog-brands';
import { canonicalAdminProductRepository } from './canonical-admin-product';

const defaultDependencies: CreateAdminProductDependencies = {
  authorize: () => requireFeatureIdentity23C('vehicle-administration', 'write'),
  createRepository: () => new LegacySupabaseAdapter(),
  revalidate: revalidatePath,
};

export async function executeAdminProductCreation(
  formData: FormData,
): Promise<CreateAdministrativeVehicleActionStateDto> {
  const brand = String(formData.get('brand') ?? '').trim();
  const brands = await loadExistingCatalogBrands();
  if (!brands.includes(brand)) {
    return {
      status: 'error',
      values: {
        brand,
        model: String(formData.get('model') ?? ''),
        version: String(formData.get('version') ?? ''),
        modelYear: String(formData.get('modelYear') ?? ''),
        isActive: false,
        isPublic: false,
      },
      fieldErrors: { brand: ['Selecione uma marca já cadastrada.'] },
    };
  }
  if (process.env.APP_ENV === 'qa') {
    const session = await requireFeatureIdentity23C('vehicle-administration', 'write');
    return executeCreation(formData, {
      ...defaultDependencies,
      authorize: async () => session,
      createRepository: () => canonicalAdminProductRepository(session.profile.id, formData),
    });
  }
  return executeCreation(formData, defaultDependencies);
}
