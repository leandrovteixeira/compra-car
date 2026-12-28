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
    (input.selectionToken != null &&
      (typeof input.selectionToken !== 'string' ||
        !/^[a-f0-9]{32}$/u.test(input.selectionToken))) ||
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
    selectionToken: typeof input.selectionToken === 'string' ? input.selectionToken : null,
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
  MMV_REVIEW_STALE: 'O cadastro mudou. Atualize a revisão e confira novamente.',
  MMV_EXACT_EXISTS: 'Este veículo já existe. Atualize a busca.',
  MMV_TARGET_INCOMPATIBLE: 'Confira se marca, modelo e versão correspondem ao veículo selecionado.',
  MMV_PRODUCT_INCOMPATIBLE: 'Confira marca e modelo do cadastro atual.',
  MMV_PRODUCT_CONFLICT:
    'Já existe outro cadastro desta versão no mesmo ano-modelo. Confira os registros.',
  MMV_OFFICIAL_REFERENCE_REQUIRED: 'Confira a fonte para resolver esta inconsistência.',
  MMV_CONFIRMATION_REQUIRED: 'Confira marca, modelo e versão antes de confirmar.',
  MMV_DISTINCT_CONFIRMATION_REQUIRED: 'Confira se esta é uma versão comercial diferente.',
  MMV_PRODUCT_CORRECTION_REQUIRED: 'Confira marca, modelo e versão antes de confirmar a alteração.',
  MMV_PRODUCT_ALREADY_LINKED: 'Este cadastro já foi atualizado. Atualize a fila.',
  MMV_REVIEW_ALREADY_DECIDED: 'Esta identidade já foi decidida. Atualize a fila.',
  MMV_OPERATOR_NOT_AUTHORIZED: 'Você não tem permissão para concluir esta revisão.',
};
