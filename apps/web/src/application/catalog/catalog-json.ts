/** Hide obsolete storage metadata in technical views without mutating persisted evidence. */
export function catalogJsonReplacer(key: string, value: unknown): unknown {
  if (
    key === 'operatorMessage' &&
    typeof value === 'string' &&
    /\bPY\b|produ[cç][aã]o|fabrica[cç][aã]o/iu.test(value)
  )
    return undefined;
  return /^(?:raw)?production_?year(?:status|observation)?$/iu.test(key) ? undefined : value;
}

/** Historic finding titles may contain a retired year pair; display only the canonical MY. */
export function catalogFindingTitle(
  title: string,
  subject: Readonly<Record<string, unknown>>,
  agentType: string,
): string {
  if (agentType !== 'PRODUCT_YEAR' && agentType !== 'MODEL_YEAR') return title;
  return [
    subject.brand,
    subject.model,
    subject.officialVersionLabel,
    typeof subject.modelYear === 'number' ? `MY${subject.modelYear}` : 'Ano-modelo',
  ]
    .filter((value) => typeof value === 'string' && value.trim())
    .join(' ');
}
