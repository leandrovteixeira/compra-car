const MINIMUM_VEHICLE_YEAR = 2001;
/** MODEL YEAR is independent of any historical manufacturing data. */
export function createModelYearOptions(currentYear: number): readonly number[] {
  const maximumYear = currentYear + 2;
  return Array.from({ length: maximumYear - MINIMUM_VEHICLE_YEAR + 1 }, (_, i) => maximumYear - i);
}
