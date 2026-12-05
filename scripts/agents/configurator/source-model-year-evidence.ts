/**
 * Extracts explicitly declared MY hints from official source file names and
 * small, separately observed metadata labels. Does not infer MY from
 * commercial 26/27 labels or publication dates.
 */
export type SourceModelYearDecision =
  | { status: 'MATCH'; modelYear: number; signals: readonly string[] }
  | { status: 'MISMATCH'; modelYear: number; signals: readonly string[] }
  | { status: 'CONFLICT'; modelYear: null; signals: readonly string[] }
  | { status: 'UNRESOLVED'; modelYear: null; signals: readonly string[] };

export function validateExplicitSourceModelYear(input: {
  sourceUrl: string;
  /** Metadata heading observed from the source; not all PDF contents. */
  sourceLabel?: string;
  targetModelYear: number;
}): SourceModelYearDecision {
  const parsed = new URL(input.sourceUrl);
  if (parsed.protocol !== 'https:' || !Number.isInteger(input.targetModelYear) ||
      input.targetModelYear < 1990 || input.targetModelYear > 2200) {
    throw new Error('SPEC_SOURCE_MY_INPUT_INVALID');
  }
  const text = [parsed.pathname, input.sourceLabel ?? ''].join(' ');
  const years: number[] = [];
  const matches: string[] = [];
  const rx = /\bMY[\s_-]?(20\d{2}|\d{2})\b|\bMODEL\s+YEAR[\s:]+(20\d{2})\b/giu;
  for (const match of text.matchAll(rx)) {
    const value = match[1] ?? match[2]!;
    const year = value.length === 2 ? 2000 + Number(value) : Number(value);
    matches.push(match[0]);
    years.push(year);
  }
  const unique = [...new Set(years)];
  if (!unique.length) return { status: 'UNRESOLVED', modelYear: null, signals: matches };
  if (unique.length > 1) return { status: 'CONFLICT', modelYear: null, signals: matches };
  const year = unique[0]!;
  return {
    status: year === input.targetModelYear ? 'MATCH' : 'MISMATCH',
    modelYear: year, signals: matches,
  };
}

export function assertSourceModelYearBeforeSpecApplication(input: {
  sourceUrl: string;
  sourceLabel?: string;
  targetModelYear: number;
}): void {
  const validation = validateExplicitSourceModelYear(input);
  if (validation.status !== 'MATCH') {
    throw new Error('SPEC_SOURCE_MY_' + validation.status);
  }
}
