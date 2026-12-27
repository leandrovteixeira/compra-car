import type { MmvResolutionCommand, MmvResolutionIdentity } from '@compra-car/contracts';

export const mmvUuid = (value: unknown): value is string =>
  typeof value === 'string' &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu.test(value);

const text = (value: unknown, max: number) =>
  typeof value === 'string' && value.trim().length <= max ? value.trim() : null;

export function parseMmvIdentity(
  value: unknown,
  allowIncomplete = false,
): MmvResolutionIdentity | null {
  if (!value || typeof value !== 'object') return null;
  const input = value as Record<string, unknown>;
  const brand = text(input.brand, 120);
  const model = text(input.model, 200);
  const version = text(input.version ?? '', 200);
  if (
    brand === null ||
    model === null ||
    (!allowIncomplete && (!brand || !model)) ||
    version === null
  )
    return null;
  if (input.propulsion && !['ICE', 'MHEV', 'HEV', 'PHEV', 'BEV'].includes(String(input.propulsion)))
    return null;
  return {
    brand,
    model,
    version,
    powertrain: text(input.powertrain, 200) || null,
    propulsion: text(input.propulsion, 10) || null,
    bodyStyle: text(input.bodyStyle, 200) || null,
  };
}

export function parseMmvCommand(value: unknown): MmvResolutionCommand | null {
  if (!value || typeof value !== 'object') return null;
  const input = value as Record<string, unknown>;
  const identity = parseMmvIdentity(input.identity, input.action === 'REJECT');
  const note = text(input.note ?? '', 4000);
  if (
    !identity ||
    note === null ||
    !['LINK', 'CREATE', 'REJECT'].includes(String(input.action)) ||
    !mmvUuid(input.idempotencyKey) ||
    (input.action === 'LINK' && !mmvUuid(input.mmvId)) ||
    typeof input.findingFingerprint !== 'string' ||
    input.findingFingerprint.length > 4000 ||
    typeof input.contextToken !== 'string' ||
    input.contextToken.length > 200 ||
    !Array.isArray(input.evidenceIds) ||
    input.evidenceIds.length > 30 ||
    !input.evidenceIds.every(mmvUuid)
  )
    return null;
  const ref = input.reference as Record<string, unknown> | null;
  const reference =
    ref && typeof ref === 'object'
      ? { url: text(ref.url, 2000) ?? '', excerpt: text(ref.excerpt, 1000) ?? '' }
      : null;
  if (reference?.url && !/^https:\/\/[^\s]+$/u.test(reference.url)) return null;
  return {
    action: input.action as MmvResolutionCommand['action'],
    identity,
    note,
    findingFingerprint: input.findingFingerprint,
    contextToken: input.contextToken,
    idempotencyKey: input.idempotencyKey,
    mmvId: mmvUuid(input.mmvId) ? input.mmvId : null,
    confirmed: input.confirmed === true,
    distinctConfirmed: input.distinctConfirmed === true,
    sameProductConfirmed: input.sameProductConfirmed === true,
    evidenceIds: input.evidenceIds as string[],
    reference,
  };
}

export const mmvResolutionMessages: Readonly<Record<string, string>> = {
  MMV_REVIEW_NOT_ACTIVE:
    'Esta revisão não está mais ativa. Atualize a fila para conferir seu estado atual.',
  MMV_REVIEW_STALE: 'O produto ou a evidência mudou. Atualize o contexto e confira novamente.',
  MMV_EXACT_EXISTS: 'Já existe MMV equivalente ou alias confirmado. Selecione VINCULAR MMV.',
  MMV_TARGET_INCOMPATIBLE:
    'O MMV selecionado não corresponde à identidade comercial e técnica validada.',
  MMV_PRODUCT_INCOMPATIBLE: 'Marca e modelo precisam corresponder ao produto atual.',
  MMV_PRODUCT_CONFLICT:
    'Outro produto já está associado a esse MMV e ano-modelo. O vínculo exige revisão do conflito.',
  MMV_OFFICIAL_REFERENCE_REQUIRED:
    'Selecione uma evidência oficial ou informe a referência oficial conferida.',
  MMV_CONFIRMATION_REQUIRED:
    'Confirme a identidade com base nas fontes e registre uma justificativa de pelo menos 20 caracteres.',
  MMV_DISTINCT_CONFIRMATION_REQUIRED:
    'Confirme e justifique por que esta versão comercial é distinta dos candidatos existentes.',
  MMV_PRODUCT_CORRECTION_REQUIRED:
    'Confirme nas fontes que o nome corrigido identifica a mesma versão e configuração do produto atual.',
  MMV_PRODUCT_ALREADY_LINKED: 'Este produto já possui vínculo MMV. Atualize a fila.',
  MMV_REVIEW_ALREADY_DECIDED: 'Esta identidade já foi decidida. Atualize a fila.',
  MMV_OPERATOR_NOT_AUTHORIZED: 'Operador sem permissão para resolver MMV.',
};
