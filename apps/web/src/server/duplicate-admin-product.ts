import 'server-only';

import { LegacySupabaseAdapter } from '@compra-car/adapter-supabase';
import type { CreateAdministrativeVehicleActionStateDto } from '@compra-car/contracts';
import { revalidatePath } from 'next/cache';

import {
  executeAdminProductDuplication as executeDuplication,
  type DuplicateAdminProductDependencies,
} from '@/application/admin/duplicate-admin-product';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { canonicalAdminProductRepository } from './canonical-admin-product';

const defaultDependencies: DuplicateAdminProductDependencies = {
  authorize: () => requireFeatureIdentity23C('vehicle-administration', 'write'),
  createRepository: () => new LegacySupabaseAdapter(),
  revalidate: revalidatePath,
};

export async function executeAdminProductDuplication(
  sourceProductId: string,
  formData: FormData,
): Promise<CreateAdministrativeVehicleActionStateDto> {
  if (process.env.APP_ENV === 'qa') {
    const session = await requireFeatureIdentity23C('vehicle-administration', 'write');
    return executeDuplication(sourceProductId, formData, {
      ...defaultDependencies,
      authorize: async () => session,
      createRepository: () => canonicalAdminProductRepository(session.profile.id, formData),
    });
  }
  return executeDuplication(sourceProductId, formData, defaultDependencies);
}
