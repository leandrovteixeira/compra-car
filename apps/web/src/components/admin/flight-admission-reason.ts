const reasons: Record<string, string> = {
  GATE_OFF: 'Gate global desligado',
  UX_GATE_REQUIRED: 'Recibo do Gate ausente na revisão',
  AGENT_DISABLED: 'Agente desligado',
  BRAND_AGENT_DISABLED: 'Agente desligado para esta marca',
  BRAND_DISABLED: 'Marca desligada',
  GLOBAL_PAUSED: 'Operação pausada',
  SUPERVISED_REQUIRED: 'Requer modo supervisionado',
  TOKEN_LIMIT: 'Limite de tokens insuficiente',
  JOB_LIMIT: 'Reserva acima do teto por job',
  DAY_LIMIT: 'Limite diário global atingido',
  MONTH_LIMIT: 'Limite mensal atingido',
  AGENT_LIMIT: 'Limite diário do agente atingido',
  SLOT_BUSY: 'Aguardando vaga de execução',
  SCHEDULE_WAIT: 'Fora da janela de execução',
  WAIT_HOURLY_PASS: 'Aguardando avaliação horária desta revisão',
  NO_NEW_EVIDENCE: 'Sem nova ambiguidade comprovada',
  NO_ELIGIBLE_GAP: 'Sem lacuna elegível após verificar dependências e dados atuais',
  ALREADY_ATTEMPTED: 'Evidência já enviada',
  RETRY_WAIT: 'Aguardando nova tentativa',
  NO_OFFICIAL_SOURCE: 'Aguardando captura de fonte oficial',
  NO_UNRESOLVED_IDENTITY: 'Sem ambiguidade de modelo ou versão na fonte',
  NO_UNRESOLVED_YEAR: 'Sem novo ano-modelo elegível após verificar FIPE, histórico e revisões',
  ELIGIBLE: 'Elegível para reserva',
};

export function flightAdmissionReason(code: string) {
  return Object.hasOwn(reasons, code) ? reasons[code] + ' (' + code + ')' : code;
}
