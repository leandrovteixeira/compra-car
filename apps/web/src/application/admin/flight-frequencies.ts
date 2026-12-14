/** Values are runs per São Paulo calendar day, never dropdown indexes. */
export const flightFrequencies = [0, 1, 2, 3, 4, 6, 8, 12, 24] as const;
export function flightFrequencyLabel(n: (typeof flightFrequencies)[number]) {
  if (n === 0) return 'Manual';
  if (n === 24) return 'A cada hora';
  return n + 'x/dia';
}
