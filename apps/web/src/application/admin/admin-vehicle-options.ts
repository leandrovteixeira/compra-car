import type { ManualPriceBatchProductOptionDto } from '@compra-car/contracts';
import { normalizeVehicleSearch } from '@/application/catalog/vehicle-search';

/** Administrative visibility is independent of publication to the public catalog. */
export function adminVehicleOptions(
  options: readonly ManualPriceBatchProductOptionDto[],
  brand = '',
  activeOnly = false,
) {
  const prefix = normalizeVehicleSearch(brand.trim());
  return options.filter(
    (option) =>
      (!activeOnly || option.isActive) &&
      (!prefix || normalizeVehicleSearch(option.displayName).startsWith(prefix + ' ')),
  );
}
