import { describe, expect, it, vi } from 'vitest';
import {
  CreateAdministrativeVehicle,
  UpdateAdministrativeVehicle,
  administrativeVehicleIdentity,
  type AdministrativeVehicleInput,
  type AdministrativeVehicleRepository,
} from '../src';

describe('MY-only operational contract', () => {
  it.each(['PRO', 'MAX'])(
    'creates and edits BAIC T1 %s MY2027 without manufacturing data',
    async (version) => {
      const input: AdministrativeVehicleInput = {
        brand: 'BAIC',
        model: 'Arcfox T1',
        version,
        modelYear: 2027,
        isActive: true,
        isPublic: false,
      };
      const repository: AdministrativeVehicleRepository = {
        findAdministrativeVehicleDuplicate: vi.fn(async () => false),
        createAdministrativeVehicle: vi.fn(async () => ({
          status: 'created' as const,
          id: '1240',
        })),
        getAdministrativeVehicleById: vi.fn(async () => ({ id: '1240', ...input })),
        updateAdministrativeVehicle: vi.fn(async () => ({ status: 'updated' as const })),
      };
      expect(await new CreateAdministrativeVehicle(repository).execute(input)).toEqual({
        ok: true,
        id: '1240',
      });
      expect(
        await new UpdateAdministrativeVehicle(repository).execute('1240', input),
      ).toMatchObject({ ok: true });
      expect(repository.createAdministrativeVehicle).toHaveBeenCalledWith(input);
      expect(repository.updateAdministrativeVehicle).toHaveBeenCalledWith('1240', input);
    },
  );
  it.each([null, 2026])(
    'edits unchanged historical identities with metadata %s without resolving old duplicates',
    async (productionYear) => {
      const input = {
        brand: 'BAIC',
        model: 'Arcfox T1',
        version: 'PRO',
        modelYear: 2027,
        isActive: true,
        isPublic: false,
      };
      const historical = { id: '1240', ...input, productionYear };
      const repository: AdministrativeVehicleRepository = {
        findAdministrativeVehicleDuplicate: vi.fn(async () => true),
        createAdministrativeVehicle: vi.fn(async () => ({ status: 'duplicate' as const })),
        getAdministrativeVehicleById: vi.fn(async () => historical),
        updateAdministrativeVehicle: vi.fn(async () => ({ status: 'updated' as const })),
      };
      expect(administrativeVehicleIdentity(historical)).toBe(
        administrativeVehicleIdentity(Object.assign({}, historical, { productionYear: 1900 })),
      );
      expect(
        await new UpdateAdministrativeVehicle(repository).execute('1240', {
          ...input,
          isPublic: true,
        }),
      ).toMatchObject({ ok: true });
      expect(repository.findAdministrativeVehicleDuplicate).not.toHaveBeenCalled();
      expect(repository.updateAdministrativeVehicle).toHaveBeenCalledWith('1240', {
        ...input,
        isPublic: true,
      });
      expect(
        await new UpdateAdministrativeVehicle(repository).execute('1240', {
          ...input,
          modelYear: 2028,
        }),
      ).toMatchObject({ ok: false, code: 'DUPLICATE' });
    },
  );
});
