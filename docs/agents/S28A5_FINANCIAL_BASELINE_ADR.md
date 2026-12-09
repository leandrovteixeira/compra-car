# ADR — Marco financeiro QA e autorização de um Price compacto

O CSV S28A5_QA_UNKNOWN identifica 12 reservas. Seis têm estimativa
associada e precisam de evidência adicional. Seis permanecem exposição
não resolvida. Nenhuma tem confirmação financeira atribuível.
Associações temporais não comprovam envio, não envio ou cobrança.

A exposição UNKNOWN soma US$ 18,440742. Brand 9,840742, MMV 4, MY 2,60
e Price 2. Antes do corte, o diário fica sem saldo, e a exposição deixa
no máximo US$ 81,559258 no mês antes das demais despesas. Price sozinho
já excede US$ 1 por tipo/dia. Zero jobs ativos ou em fila e zero reservas
PENDING não comprovam quiescência de chamadas diretas.

## Plano de execução após autorização

1. Manter política pausada, confirmar quiescência de worker, CLIs e
   chamadas externas e exportar reservas, telemetria e custo agregado.
2. Conferir `qa_s28_baseline_preflight` e seu fingerprint. Após
   aprovação explícita, chamar `qa_s28_record_baseline` com chave
   idempotente, revisão, operador e justificativa.
3. Validar a separação pelo timestamp de admissão. O corte preserva
   reservas e evidências antigas e exclui sua exposição dos tetos
   globais da nova janela. Custos agregados tardios ficam no ledger
   do provedor e não são atribuídos por data de ingestão. O teto
   individual do escopo continua intacto.
4. Com worker quiescente, preparar um job marcado `supervisedPrice`
   num escopo com saldo individual. Conferir a política sombra e
   usar `qa_s28_permit_price` para uma única revisão e job.
5. Pausar com `qa_s28_pause_admissions`. Nova revisão invalida
   permissões anteriores ao envio. Requisições já autorizadas
   mantêm a reserva e a auditoria.

## Flight Control

O backend pode ler a revisão vigente, o corte, o inventário e os
snapshots. Alterações usam RPC com autorização, revisão e razão.
O permit e o corte são operações separadas. A interface fica para 28C.

## Validação

Uma transação revertida usou cutoff sintético, revisão, permit, claim
e contagem simulada. Verificou reserva e hash vinculados, recusa de
retry e liquidação sintética de US$ 0,01 com saldo de US$ 0,99.
O RPC de corte não foi executado sobre dados históricos.

NO-GO até validar o contador oficial, autorização e quiescência
para corte, concorrência e janelas isoladas e configuração efetiva.
