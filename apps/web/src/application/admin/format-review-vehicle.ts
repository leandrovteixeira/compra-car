export function formatReviewVehicle(
  brand: string | null,
  model: string | null,
  version: string | null,
  modelYear: string | null,
): string {
  const label = version?.trim();
  const year = modelYear?.trim();
  const versionYear = label?.match(/(?:^|\s)(?:MY\s*)?(\d{4})$/iu)?.[1];
  return [brand, model, label, year === versionYear ? null : year].filter(Boolean).join(' ');
}
