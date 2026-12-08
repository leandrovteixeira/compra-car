# Orçamento e telemetria de agentes

Os 59 registros históricos de QA estão no CSV desta pasta. A coluna
distance mede o intervalo entre reserva e claim. É uma associação temporal,
não uma chave canônica. Para Jeep, a associação veio da janela da execução
e da telemetria. As associações não foram gravadas no banco.

## Cobertura dos caminhos

| Agente e caminho | Admissão | Telemetria | Liquidação atual |
| --- | --- | --- | --- |
| Brand Connector no worker | Reserva por marca e job no contrato proposto | Tokens, pesquisas, estimativa | Mantém UNKNOWN até evidência financeira |
| MMV no worker | Reserva por marca e job no contrato proposto | Pesquisa e adjudicação | Mantém UNKNOWN no fluxo genérico |
| MY no worker | Reserva paga independente. Fluxo derivado sem chamada conforme gate existente | Cobertura desigual nas execuções históricas | Mantém UNKNOWN quando faltam recibos |
| Spec PDF/HTML/XLS no worker | Reserva por marca e job nos caminhos pagos | Recibos específicos por fonte | A correção local retira a liquidação automática por estimativa |
| Price no worker | Reserva quando usa IA, com limite específico do compacto | Recibos do compacto e telemetria do agente | A correção local retira a liquidação automática por estimativa |
| FIPE | Provedor e limite próprio. Não é chamada LLM no Agent | Requisições do provedor | Fora do contrato de IA |
| Watcher AI, geração visual, pesquisa batch e CLIs diretos | Contratos independentes ou gates locais | Varia por caminho | Migração ao contrato continua pendente |

As 11 UNKNOWN não serão liberadas com base em estimativa, ausência de
telemetria ou idade. Cinco têm estimativas encontradas para execuções
concluídas (Ford Brand/MMV, Jeep Brand/MMV e MG Brand). Três falharam
(GWM MY, BYD MY e GWM Brand), e três concluíram sem recibo correlacionado
(GWM MY, Toyota MY e Kia Price). A falha GWM Brand registrou
CONNECTOR_ALREADY_ACTIVE. O erro das duas falhas de MY é genérico.
Dentro das 48 liquidadas, 41 estão marcadas PROVIDER_USAGE e sete
OPERATOR_CONFIRMED_OPENAI_USAGE. O rótulo histórico não comprova fatura.

## Política

- A reserva conserva o valor máximo autorizado e vincula o job à admissão.
  A repetição do job com reserva existente fica bloqueada para impedir
  uma segunda chamada. Finalizar é idempotente e preserva o valor retido.
- A estimativa permanece nos recibos de telemetria. O saldo desconta o
  valor retido e os valores liquidados. O valor faturado requer evidência
  verificável do provedor. A liquidação deve ser idempotente por reserva
  e fonte e guardar o identificador externo da evidência financeira.
- Timeout e falha depois da admissão ficam UNKNOWN até confirmação.
  Liberar a zero exige prova registrada de que a chamada não foi iniciada
  ou confirmação explícita do provedor. Uma confirmação acima da reserva
  precisa de tratamento de sobreconsumo, sem reescrever o teto.
- O snapshot de backend preserva jobs, runs e status do Flight Control.
  Para reservas legadas sem vínculo explícito, expõe os dados da própria
  reserva sem atribuir uma telemetria por proximidade.

## Resolução das reservas históricas

1. Agrupar cada reserva pela marca, agente e janela temporal. Preservar os
   IDs do job, run e recibo e marcar correspondências inferidas.
2. Com confirmação financeira atribuível à execução, registrar a referência
   externa e o valor confirmado antes de usar a conciliação existente.
   Repetir a mesma operação deve devolver o mesmo saldo.
3. Para estimativa, ausência de recibo, timeout ou erro genérico, manter
   UNKNOWN. Falha só permite baixa a zero com prova positiva de não envio
   ou confirmação do provedor. Acima do reservado, encaminhar para tratamento
   financeiro sem ajustar o teto ou imputar valor inferior.
4. Conferir saldo antes e depois e guardar a referência da decisão no
   registro operacional. A auditoria desta sprint não altera registros.

## Especificação para Produção

Usar orçamento global por dia UTC, com teto configurado pelo operador,
fila compartilhada e classe de prioridade explícita. Reservar antes da
concessão de um slot em transação. Aplicar limite global e por agente,
prioridade com envelhecimento, timeout de fila e interrupção de novas
admissões ao atingir o saldo. Reservas de dias anteriores ainda incertas
devem continuar visíveis e entrar na exposição global. Expor custo
confirmado, estimativa, fila e concorrência no Flight Control. A proteção
deve combinar limites de chamada, timeout, teto de output e cota no
projeto do provedor. Aprovar essa política separadamente da correção QA.
