export type ReviewActionability = Readonly<{
  revision: 'ACTIONABLE_REVIEW_V1';
  status: 'READY' | 'HUMAN' | 'INVESTIGATING' | 'DECIDED';
  reason: string;
  actions: readonly string[];
  agent: string | null;
  brand: string | null;
  recovery: string | null;
}>;

const effectiveActions = new Set([
  'ACCEPT',
  'CONFIRM_MY',
  'RESOLVE_MMV',
  'CANONICALIZE_SPEC',
  'ACTIVATE_CONNECTOR',
]);
/** A rejection button alone never qualifies an incomplete discovery for the active queue. */
export function isActionableReview(value: ReviewActionability | undefined): boolean {
  return (
    value?.revision === 'ACTIONABLE_REVIEW_V1' &&
    (value.status === 'READY' || value.status === 'HUMAN') &&
    Array.isArray(value.actions) &&
    value.actions.some((action) => effectiveActions.has(action))
  );
}

export function reviewInvestigationMessage(reason: string): string {
  if (/YEAR|PRICE_MY|MODEL_YEAR/u.test(reason)) return 'Buscando comprovação do ano-modelo.';
  if (/IDENTITY|MMV|FIPE/u.test(reason)) return 'Conferindo a identidade e as correspondências.';
  if (/BUDGET|FINANC/u.test(reason))
    return 'A investigação será retomada quando houver orçamento disponível.';
  if (/SPEC|DOCUMENT/u.test(reason)) return 'Buscando evidências técnicas aplicáveis à versão.';
  return 'Conferindo a fonte oficial, o valor e as condições comerciais.';
}
