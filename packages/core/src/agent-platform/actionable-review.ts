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

/** Current reconciliation is the only presentation authority; original findings remain audit data. */
export function reconciledReviewPresentation(value: ReviewActionability | undefined) {
  const actionable = isActionableReview(value);
  const recommendation = !value
    ? 'Atualizando evidências da revisão.'
    : value.status === 'DECIDED'
      ? 'Decisão registrada.'
      : !actionable
        ? reviewInvestigationMessage(value.reason)
        : value.actions.includes('CONFIRM_MY')
          ? 'Confirmar ano-modelo aplicável'
          : value.actions.includes('RESOLVE_MMV')
            ? 'Conferir marca, modelo e versão'
            : value.actions.includes('CANONICALIZE_SPEC')
              ? 'Selecionar especificação correspondente'
              : 'Conferir evidência e decidir';
  return {
    contract: value ?? null,
    reasonCode: value?.reason ?? null,
    evidenceAssessment: value ? { ...value, readiness: value.status } : null,
    actionable,
    recommendation,
  };
}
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
