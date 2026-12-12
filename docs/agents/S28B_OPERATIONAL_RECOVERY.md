# Sprint 28B — recuperação operacional em QA

Worker final: deployment `6271b2ff-2473-4c25-9daf-918e653bb4fc`, SUCCESS,
commit `8c7988571b1c0ef9e7877ebb1685add0bfc770e1`, branch
`fix/s28b-price-recovery`. Build Linux passou com 33 testes OpenAI, dois
recibos Supabase, 23 testes Worker e quatro typechecks de pacotes.
Startup às 15:19:27 confirmou `QA_GATE_POSTFLIGHT WORKER OFF providerAttempts=0`;
loop iniciou normalmente. O SX abaixo executou no deployment anterior com
a mesma correção de cache; o deployment final acrescenta o encaminhamento MY.

Em 12/12/2026 às 15:07 (Brasília), o SX Prestige 2027, produto 1233,
concluiu no Worker QA `69cf349b-0445-4d97-830e-554de6abccca`, commit
`8b737397f31fe059b1a5eeb6f53df3cc42cb65c3`. Produção e Legacy preservados.

## Tentativa corrigida

- Autorização renovada: `69c3e0e6-dfd1-4f60-ae6b-74655cf4fe79`, revisão 47.
- Job: `11006ef3-f421-49e8-ae24-192c52616110`, COMPLETED.
- Run: `b66c8b43-42a7-4bce-85e7-7b720151d670`.
- Modelo: `gpt-5.6-luna`; corpo sem `prompt_cache_retention`, store=false,
  sem background, uma chamada, max_output_tokens=1100, retries=0.
- Hash: `11c78e0d84a57fc2780322fc6d734d81b45d9ca0c10a3527c03494d9f44a434e`.
- Contador oficial: 337; hash do contador:
  `fc1a422b9e2b3cfb613084a0973c022344e20bb00750fc859596243d027d6f90`.
- MMV `9670764e-ea37-46e0-a24d-9d20da73d9f9`, MY2027 e evidenceVersion
  `726f9a9cddd53b1125bf552b3a3f5e1f` revalidados antes da autorização.
- HTTP200; request `req_90437906b81044569bce5e89ab9acb5d`;
  response `resp_0407c8c921fdec96016b1d8d6408ac87d28290bfedd3485459`.
- Uso retornado: 337 input, 121 output (54 reasoning incluídos); duração 9424ms.
- Diagnóstico COMPLETE_JOB, RESPONSE_RECEIVED, PERSISTED, sem erro.
  Bundle de recuperação persistido no job antes da gravação canônica.
- Exatamente um COUNT_ALLOWED e um ALLOWED; nenhum replay.

Finding `38d9fe12-b9bb-45ef-a897-970ec83cb349`, NEW_PRICE, **R$219.990,00**,
requires_review=true. A extração determinística confirmou a identidade desse
preço na fonte oficial Kia; o matcher compacto não confirmou outra evidência
ambígua (versão/MY insuficientes). Não atribuir à IA uma confirmação que ela
não fez, nem aplicar automaticamente a proposta ao catálogo.

Lote CLOSED automaticamente na revisão 48 às 15:07:37; DISABLED/paused,
Budget Control OFF, pilot_brand=null, zero RUNNING/QUEUED. Permanecem US$10/mês,
US$1/dia global, US$0,50/dia por agente, uma vaga global e uma por marca.

## Reconciliação

| Tentativa | Desfecho demonstrado | Reserva UNKNOWN |
| --- | --- | ---: |
| EX 51b05c0b… | Última etapa provada: gate autorizou; sem recibo do provedor | US$0,003041 |
| SX d9e1a43a… | HTTP400, prompt_cache_retention, req_74bd7592d5534cab9c1e03f40729fe1d | US$0,003045 |
| SX 11006ef3… | HTTP200, resultado persistido e uso retornado | US$0,003045 |

Total retido **US$0,009131**, actual_cost_usd=null nas três reservas.
Estimativa registrada no novo run: US$0,0002126; não é cobrança confirmada.
O teto de admissão usa taxas conservadoras e margem, por isso difere da estimativa.
Tabelas de uso agregado por chave/minuto e custo/dia permanecem vazias; não há
credencial administrativa disponível para consultar os endpoints financeiros.
Não foi encontrada evidência atribuível para liquidar as tentativas anteriores.
HTTP400 prova a rejeição do parâmetro; não prova custo zero. O novo sucesso não
reconcilia tentativas anteriores. EX permanece sem reenvio até obter recibo,
resultado recuperável ou evidência financeira inequívoca sobre sua tentativa.

## Integração da fila existente

Foi corrigido um desvio real: PRODUCT_YEAR com parentRunId dispensava orçamento,
mas o Worker chamava runLaunchMyJob, que pesquisa com IA. Agora encaminha para
runModelYearCli --parent-run-id --no-fipe --persist-findings, que valida o run
MMV pai concluído, marca/mercado e usa evidências existentes, sem SDK. Falha na
reutilização nunca provoca fallback pago. mmvId valida UUID e restringe o
processamento à identidade canônica ativa pedida. Sem novas tabelas/filas.

Neste lote: Price 1 job concluído; MY, Brand, MMV, Spec 0 jobs executados.
Nenhum MMV adicional foi marcado como concluído ou aprovado sem evidência.
O SX avançou para proposta de preço revisável.

Triagem dos 20 MMVs existentes: cinco alvos chegaram a MY com motivo
MY_FALLBACK_AUTHORIZATION_REQUIRED (Ford Ranger XL CH AT, XL CH MT e Raptor;
Jeep Compass Blackhawk e Serie S). Os demais mantêm bloqueios FIPE, identidade
ou revisão. Spec para produtos existentes permanece bloqueado por revisão ou
fonte não aplicável. A reutilização MMV não substitui prova explícita do MY.

PENDENTE: calibrar e validar o corpo/uso máximo dos transportes pagos MY,
Brand, MMV e Spec nos contratos de admissão existentes. MY launch ainda utiliza
pesquisa em background; Brand/MMV possuem envelope anterior incompatível com
o limite diário. O gate QA também exige autorização de envio correspondente.
Não foram liberados esses caminhos, NG ou Watcher AI. Próximo trabalho é
integrar esses contratos e resolver revisões/fontes, sem mecanismo paralelo.

## Validação

- Antes do lote: 33 testes OpenAI + 2 recibos Supabase, typecheck e build passaram.
- Após integração MY: 23 testes Worker (MY/Price/budget/Spec) + 4 domínio MY passaram.
  ESLint nos cinco arquivos TypeScript alterados passou.
- Typecheck global: nove tarefas passaram. Build global passou.
- pnpm lint executado: oito erros preexistentes em core.
- pnpm test executado: 1573 passaram, dez falharam em core, mesmos testes da base.
- pnpm format:check executado: 436 arquivos da base continuam apontados após
  formatação dos arquivos novos; não se reformata o legado da branch.
- Rollback de lote sintético agora rejeita PRICE_BATCH_STALE_SCOPE, pois o
  novo finding real exige revisão. Não se removeu o bloqueio para repetir teste.
- Integração read-only `scripts/agents/test/s28b-price-operational-postflight.sql`
  passou: recibo, parsing, finding, bundle, um envio, UNKNOWN preservado,
  limites, fechamento e pausa. Não invoca SDK nem grava dados.
- Inspeção visual autenticada do Flight Control permanece PENDENTE por ausência
  de navegador conectado; leitura/renderização segura já testada no Web QA.

GO para revisão do finding SX e continuidade técnica dos contratos existentes.
NO-GO para replay EX, reaplicação SX sem revisão ou novos agentes pagos sem
admissão e envelope demonstrados.
