# Recuperação FIPE e prontidão multiagente

O transporte FIPE classifica timeout, erro de rede, código HTTP e resposta inválida sem persistir URL ou payload na falha. Uma única repetição de GET por execução é admitida para HTTP 502/503/504, timeout ou causas transitórias enumeradas. Cada tentativa ocupa o mesmo orçamento de requisições. Throttling, JSON inválido e causas genéricas encerram o trabalho.

O avanço do lote existente pode reenfileirar uma única vez o mesmo Agent Job de um lote encerrado. Exige evidência idêntica, aprovação de lote vigente, tentativa original única, falha transitória enumerada e ausência de run e de reserva atribuível. O estado do erro anterior e a autorização de origem ficam preservados no input e na política anterior. Jobs concluídos, falhas genéricas e tentativas esgotadas seguem bloqueados. Os quatro MMVs concluídos sem vínculo permanecem fora da recuperação.

Blackhawk recebeu FIPE_HTTP_502, está sem run ou reserva, com identidade e evidência vigentes. Longitude Night Eagle falhou com AGENT_JOB_EXECUTION_FAILED. A duração de 15,8 s é compatível com o timeout de 15 s, mas a telemetria anterior não confirma a causa. O erro genérico não autoriza retry.

## Gates de execução paga em QA

- MY apresenta seis MMVs com ano-modelo canônico, sete bloqueados por dependência/revisão, dois sem desfecho FIPE, quatro que exigem autorização de fallback e um sem recibo. O atual gate 28A autoriza envio apenas para Price compacto com os recibos correspondentes.
- Price apresenta dois produtos candidatos ao contrato compacto e quatro bloqueados. Não há perfil priceCompact, permissão, requisição congelada com contagem verificada ou autorização de lote de custo demonstrada.
- Spec apresenta quatro produtos bloqueados por dependência ou revisão e dois sem fonte aplicável. A elegibilidade de Spec e de Price é consultada separadamente.
- Watcher não apresenta handoff aprovado com o recibo necessário para Brand. Brand e MMV não têm caminho de envio admitido pelo gate vigente.
- NG pago permanece fechado. A execução vision legada não possui recibo 28A. A evidência determinística local não abre transporte.

As leituras acima são de elegibilidade, sem criação de jobs pagos. A capacidade interna global atual é US$ 10 no mês e US$ 1 no dia, antes da reserva. O teto diário por agente é US$ 0,50. A pausa e a admissão paga permanecem fechadas. As reservas históricas anteriores ao marco zero continuam no ledger.
