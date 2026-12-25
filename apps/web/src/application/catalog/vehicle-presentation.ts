import type { CatalogVehicleDto } from '@compra-car/contracts';
export function formatModelYear(modelYear: string): string {
  return modelYear.trim();
}
export function formatCompactVehicleName(vehicle: CatalogVehicleDto): string {
  const identity = [vehicle.brand, vehicle.model, vehicle.version]
    .map((v) => v.trim())
    .filter(Boolean)
    .join(' ');
  return `${identity} · ${formatModelYear(vehicle.modelYear)}`;
}
export function formatVehicleVersionOption(vehicle: CatalogVehicleDto): string {
  return `${vehicle.version} · ${formatModelYear(vehicle.modelYear)}`;
}
