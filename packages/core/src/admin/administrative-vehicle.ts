import { normalizeVehicleText, vehicleTextComparisonKey } from './vehicle-text-normalization';

export interface AdministrativeVehicleInput {
  readonly brand: string;
  readonly model: string;
  readonly version: string;
  readonly modelYear: number;
  readonly isActive: boolean;
  readonly isPublic: boolean;
}

export interface AdministrativeVehicle extends AdministrativeVehicleInput {
  readonly id: string;
}

export type AdministrativeVehicleStatusPatch =
  | { readonly isActive: boolean; readonly isPublic?: never }
  | { readonly isPublic: boolean; readonly isActive?: never };

/** One administrative intent; deactivation must also unpublish atomically. */
export function administrativeVehicleStatusTransition(patch: AdministrativeVehicleStatusPatch) {
  if (patch.isActive === false) {
    return { changes: { isActive: false, isPublic: false }, requiresActive: false } as const;
  }
  if (patch.isActive === true) {
    return { changes: { isActive: true }, requiresActive: false } as const;
  }
  return { changes: { isPublic: patch.isPublic }, requiresActive: patch.isPublic } as const;
}

export function isValidAdministrativeVehicleStatusUpdate(
  id: unknown,
  patch: unknown,
): patch is AdministrativeVehicleStatusPatch {
  if (
    typeof id !== 'string' ||
    !/^[1-9]\d*$/u.test(id) ||
    !Number.isSafeInteger(Number(id)) ||
    patch === null ||
    typeof patch !== 'object' ||
    Array.isArray(patch)
  )
    return false;

  const keys = Object.keys(patch);
  const field = keys[0];
  return (
    keys.length === 1 &&
    (field === 'isActive' || field === 'isPublic') &&
    typeof (patch as Record<string, unknown>)[field] === 'boolean'
  );
}

export interface AdministrativeVehicleFilters {
  readonly brand?: string;
  readonly model?: string;
  readonly version?: string;
  readonly isActive?: boolean;
  readonly isPublic?: boolean;
}

export type AdministrativeVehicleField =
  'brand' | 'model' | 'version' | 'modelYear' | 'isActive' | 'isPublic';

export type AdministrativeVehicleFieldErrors = Partial<
  Readonly<Record<AdministrativeVehicleField, readonly string[]>>
>;

export type AdministrativeVehicleValidationResult =
  | { readonly ok: true; readonly data: AdministrativeVehicleInput }
  | { readonly ok: false; readonly fieldErrors: AdministrativeVehicleFieldErrors };

function addError(
  errors: Record<string, string[]>,
  field: AdministrativeVehicleField,
  message: string,
): void {
  (errors[field] ??= []).push(message);
}

function isFourDigitInteger(value: number): boolean {
  return Number.isInteger(value) && value >= 1000 && value <= 9999;
}

export function normalizeAdministrativeVehicleInput(
  input: AdministrativeVehicleInput,
): AdministrativeVehicleInput {
  return {
    modelYear: input.modelYear,
    isActive: input.isActive,
    isPublic: input.isPublic,
    brand: normalizeVehicleText(input.brand),
    model: normalizeVehicleText(input.model),
    version: normalizeVehicleText(input.version),
  };
}

export function validateAdministrativeVehicle(
  input: AdministrativeVehicleInput,
): AdministrativeVehicleValidationResult {
  const data = normalizeAdministrativeVehicleInput(input);
  const errors: Record<string, string[]> = {};

  if (!data.brand) addError(errors, 'brand', 'Informe a marca.');
  if (!data.model) addError(errors, 'model', 'Informe o modelo.');
  if (!data.version) addError(errors, 'version', 'Informe a versão.');
  if (data.isPublic && !data.isActive) {
    addError(errors, 'isPublic', 'Ative o veículo antes de publicá-lo.');
  }

  if (!isFourDigitInteger(data.modelYear) || data.modelYear <= 2000) {
    addError(errors, 'modelYear', 'O ano modelo deve ser maior que 2000.');
  }

  return Object.keys(errors).length === 0 ? { ok: true, data } : { ok: false, fieldErrors: errors };
}

export function administrativeVehicleIdentity(
  input: Pick<AdministrativeVehicleInput, 'brand' | 'model' | 'version' | 'modelYear'>,
): string {
  return [
    vehicleTextComparisonKey(input.brand),
    vehicleTextComparisonKey(input.model),
    vehicleTextComparisonKey(input.version),
    input.modelYear,
  ].join('\u001f');
}

export function formatAdministrativeVehicleName(
  input: Pick<AdministrativeVehicleInput, 'brand' | 'model' | 'version'> & {
    readonly modelYear: string | number;
  },
): string {
  return `${input.brand} ${input.model} ${input.version} ${input.modelYear}`;
}
