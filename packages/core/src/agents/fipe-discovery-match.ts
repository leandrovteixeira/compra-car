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

export function fipeObservedValuation(
  raw: Record<string, unknown>,
): { year: number; month: number; amount: number } | null {
  if (typeof raw.referenceMonth !== 'string' || typeof raw.price !== 'string') return null;
  const months = [
    'janeiro',
    'fevereiro',
    'marco',
    'abril',
    'maio',
    'junho',
    'julho',
    'agosto',
    'setembro',
    'outubro',
    'novembro',
    'dezembro',
  ];
  const reference = fipeSearchTokens(raw.referenceMonth);
  if (reference.length !== 3 || reference[1] !== 'de' || !/^20\d{2}$/.test(reference[2]!))
    return null;
  const month = months.indexOf(reference[0]!) + 1;
  if (!month || !/^R\$\s*\d{1,3}(?:\.\d{3})*,\d{2}$/.test(raw.price)) return null;
  const amount = Number(raw.price.replace(/[^\d,]/g, '').replace(',', '.'));
  return amount > 0 && Number.isFinite(amount)
    ? { year: Number(reference[2]), month, amount }
    : null;
}

/** A generic electric description can support review, never trim confirmation.
 * Extra model/trim tokens and contradictory fuel remain blockers. An unknown
 * canonical MY is an ambiguity for review, not proof of incompatibility. */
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
    (input.validatedModelYears.length > 0 &&
      !input.validatedModelYears.includes(input.modelYear)) ||
    !fipeSearchModelMatches(input.model, input.label)
  )
    return false;
  const allowed = new Set([...target, 'gwm', 'eletrico', 'eletrica', 'electric', 'bev']);
  return fipeSearchTokens(input.label).every((token) => allowed.has(token));
}
