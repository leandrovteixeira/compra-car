/** Search normalization only. Never use this key to merge commercial identities. */
export function fipeSearchTokens(value: string): readonly string[] {
  return value
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
    .split(' ')
    .filter(Boolean)
    .map((token) => (/^\d+$/.test(token) ? token.replace(/^0+(?=\d)/, '') : token));
}

export function fipeSearchModelMatches(model: string, label: string): boolean {
  const target = fipeSearchTokens(model).filter((token) => !['gwm', 'haval'].includes(token));
  const source = fipeSearchTokens(label);
  return target.length > 0 && target.every((token) => source.includes(token));
}

/** A generic electric description can support review, never trim confirmation.
 * Extra model/trim tokens, contradictory fuel and unproved MY remain blockers. */
export function fipeGenericElectricCandidate(input: {
  model: string;
  version: string;
  powertrain: string | null;
  label: string;
  fuel: string;
  modelYear: number;
  validatedModelYears: readonly number[];
}): boolean {
  const target = fipeSearchTokens(input.model);
  const descriptor = fipeSearchTokens(input.version + ' ' + (input.powertrain ?? ''));
  const fuel = fipeSearchTokens(input.fuel);
  if (
    !descriptor.some(
      (token) => /^bev\d*$/.test(token) || ['eletrico', 'eletrica'].includes(token),
    ) ||
    !fuel.includes('eletrico') ||
    fuel.some((token) => ['hibrido', 'diesel', 'gasolina', 'flex'].includes(token)) ||
    !Number.isInteger(input.modelYear) ||
    input.modelYear < 1900 ||
    input.modelYear > 2100 ||
    !input.validatedModelYears.includes(input.modelYear) ||
    !fipeSearchModelMatches(input.model, input.label)
  )
    return false;
  const allowed = new Set([...target, 'gwm', 'eletrico', 'eletrica', 'electric', 'bev']);
  return fipeSearchTokens(input.label).every((token) => allowed.has(token));
}
