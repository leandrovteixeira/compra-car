export const ENTITY_SOURCE_RESEARCH_CONTRACT = 'ENTITY_SOURCE_RESEARCH_V1' as const;
export interface EntitySourceResearchRequest {
  readonly version: typeof ENTITY_SOURCE_RESEARCH_CONTRACT;
  readonly kind: 'MM' | 'MMV' | 'PRODUCT' | 'SOURCE_OPPORTUNITY';
  readonly id: string;
  readonly goal: 'PRICE_RESEARCH' | 'SPEC_RESEARCH' | 'MM' | 'RESOLVE_IDENTITY';
}
/** Research identifies evidence gaps. It never establishes applicability or coverage. */
export function validateEntitySourceResearch(value: unknown): EntitySourceResearchRequest {
  if (!value || typeof value !== 'object' || Array.isArray(value))
    throw Error('SOURCE_RESEARCH_SCOPE_INVALID');
  const v = value as Record<string, unknown>;
  if (v.version !== ENTITY_SOURCE_RESEARCH_CONTRACT || typeof v.id !== 'string')
    throw Error('SOURCE_RESEARCH_SCOPE_INVALID');
  const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/iu;
  const valid =
    (['MM', 'MMV'].includes(String(v.kind)) &&
      uuid.test(v.id) &&
      ['PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(String(v.goal))) ||
    (v.kind === 'SOURCE_OPPORTUNITY' && uuid.test(v.id) && v.goal === 'RESOLVE_IDENTITY') ||
    (v.kind === 'PRODUCT' &&
      /^[1-9][0-9]{0,14}$/u.test(v.id) &&
      ['MM', 'PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(String(v.goal)));
  if (!valid || ['productId', 'modelYear', 'amount', 'publish'].some((k) => k in v))
    throw Error('SOURCE_RESEARCH_SCOPE_INVALID');
  return {
    version: ENTITY_SOURCE_RESEARCH_CONTRACT,
    kind: v.kind as EntitySourceResearchRequest['kind'],
    id: v.id,
    goal: v.goal as EntitySourceResearchRequest['goal'],
  };
}
