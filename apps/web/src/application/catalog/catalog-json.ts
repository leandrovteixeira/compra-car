/** Hide obsolete storage metadata in technical views without mutating persisted evidence. */
export function catalogJsonReplacer(key: string, value: unknown): unknown {
  return /^(?:raw)?production_?year(?:status|observation)?$/iu.test(key) ? undefined : value;
}
