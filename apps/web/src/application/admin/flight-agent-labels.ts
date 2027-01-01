export const flightAgents = [
  { key: 'WATCHER', label: 'Watcher', types: ['WATCHER'], paid: null },
  {
    key: 'BRAND_CONNECTOR',
    label: 'Brand Connector',
    types: ['BRAND_CONNECTOR', 'SOURCE_MONITOR'],
    paid: true,
  },
  { key: 'MMV_DISCOVERY', label: 'MMV Discovery', types: ['MMV_DISCOVERY'], paid: true },
  {
    key: 'GENERATION_CLASSIFIER',
    label: 'Generation Classifier (NG)',
    types: ['GENERATION_CLASSIFIER'],
    paid: false,
  },
  { key: 'FIPE_DISCOVERY', label: 'FIPE', types: ['FIPE_DISCOVERY'], paid: false },
  { key: 'PRODUCT_YEAR', label: 'Model Year', types: ['PRODUCT_YEAR', 'MODEL_YEAR'], paid: true },
  { key: 'SPEC_INTELLIGENCE', label: 'Spec Agent', types: ['SPEC_INTELLIGENCE'], paid: true },
  { key: 'PRICE_INTELLIGENCE', label: 'Price Agent', types: ['PRICE_INTELLIGENCE'], paid: true },
] as const;

export const agentLabel = (code: string) =>
  flightAgents.find((item) => item.types.some((type) => type === code))?.label ?? code;

const statuses: Record<string, string> = {
  QUEUED: 'Na fila',
  CLAIMED: 'Em processamento',
  RUNNING: 'Em execução',
  BLOCKED: 'Bloqueado',
  COMPLETED: 'Concluído',
  SUCCEEDED: 'Concluído',
  FAILED: 'Falhou',
  CANCELLED: 'Cancelado',
  EXHAUSTED: 'Tentativas esgotadas',
  PENDING: 'Reserva pendente',
  UNKNOWN: 'Atribuição pendente',
  WAITING: 'Aguardando revisão',
  OFF: 'Desligado',
  DISABLED: 'Desabilitado',
  SHADOW: 'Simulação',
  SUPERVISED: 'Supervisionado',
  AUTONOMOUS: 'Autônomo',
  READY: 'Pronto',
  EXPIRED: 'Expirado',
  REJECTED: 'Rejeitado',
};

export const statusLabel = (code: string | null) =>
  code ? (statuses[code] ?? 'Estado sem tradução cadastrada') : 'Indisponível';

const plannerReasons: Record<string, string> = {
  AGENT_ADMISSION_DISABLED: 'Admissão desabilitada para este agente',
  ELIGIBLE: 'Elegibilidade verificada',
  DEPENDENCY_OR_REVIEW_BLOCKED: 'Dependência ou revisão pendente',
  CANONICAL_MY_EXISTS: 'Ano-modelo canônico existente',
  HAS_CANONICAL_MY: 'Ano-modelo canônico existente',
  CURRENT_PUBLIC_PRICE_EXISTS: 'Preço público vigente',
  FIPE_FIRST_NOT_RESOLVED: 'Aguardando resolução FIPE',
  FIPE_MAPPING_PENDING: 'Vínculo FIPE pendente',
  FIPE_MY_PENDING: 'Ano-modelo FIPE pendente',
  SPEC_SOURCE_NOT_APPLICABLE: 'Fonte de especificações sem aplicabilidade comprovada',
  SPEC_PAID_AUTHORIZATION_REQUIRED: 'Autorização paga de Spec pendente',
  PRICE_COMPACT_PERMIT_REQUIRED: 'Permissão de Price compacto pendente',
  MY_FALLBACK_AUTHORIZATION_REQUIRED: 'Autorização de fallback de Ano-modelo pendente',
};
export const plannerReasonLabel = (code: string) =>
  plannerReasons[code] ?? 'Motivo técnico disponível nos detalhes';
export function exceptionKind(code: string) {
  if (/^COST_/.test(code)) return 'Financeira';
  if (/GATE|DEPENDENCY|REVIEW|POLICY|ISOLATION/.test(code)) return 'Bloqueio operacional';
  if (/RPC|TRANSPORT|PROVIDER|PERSISTENCE|NETWORK/.test(code)) return 'Integração';
  return 'Execução';
}
