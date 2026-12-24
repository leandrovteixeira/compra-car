# Sprint 28L Hotfix — Planner timeout e Worker recovery

24/12/2026. Exclusivamente Compra Car QA. Branch `fix/s28l-planner-recovery`.
Production, Legacy e alterações preexistentes da pasta principal preservados.

## Causa-raiz comprovada

O último job antes do hotfix foi criado em 23/12 às 17:01:08 BRT.
28 janelas do Planner estavam cadastradas, 24 ativas nas quatro marcas e
quatro Ford sem agenda ativa. As quatro marcas ativas ficaram na janela
23/12 às 12h BRT, next_at 18h daquele dia.

A seleção incremental executava `qa_s28b_replan_fingerprint(j)` no WHERE de
todos os históricos elegíveis e novamente no SELECT; LIMIT 10 só era aplicado
depois. Havia 56 históricos concluídos Brand Planner FIPE/MY no baseline.
O cancelamento SQLSTATE 57014 abortava a transação inteira do poll, revertendo
também tick/checkpoints e impedindo claim. WHEN OTHERS não captura query_canceled,
e o fingerprint do WHERE ficava fora do bloco de tratamento por item.
O adaptador descartava os detalhes e lançava apenas AGENT_JOB_CLAIM_FAILED.

Reprodução com role service_role, lock do Planner e rollback: timeout real em
8 segundos. Pilha: qa_s28l_catalog_max → qa_s28l_fipe_monitor →
qa_s28b_fipe_proposal → qa_s28b_stage_proposal → qa_s28b_replan_fingerprint →
claim_next_agent_job → qa_s28_flight_poll.

A 28L adicionou monitoramento de códigos confirmados ao recibo FIPE e a consulta
de MY máximo incluindo produtos históricos equivalentes. EXPLAIN mostrou, para
um MMV, hash join e varredura dos 346 produtos sem mmv_id com normalizações de
marca/modelo/versão, repetidas nas invocações. A proposta sem materialização
também repetia expressões caras por campo/ramo.

Cronologia: logs de 23/12 às 17:00:10/23/36 BRT já mostram 57014 em
qa_s28j_options → qa_s28j_candidates → qa_s28i_preflight → qa_s28_paid_plan,
antes das migrações 28L de 17:11/17:13. Portanto, a 28L agravou um caminho já
caro; não é comprovado que iniciou sozinha a indisponibilidade. A pilha atual
do replan foi reproduzida e corrigida, sem desligar o caminho financeiro.

## Correção

- Seleção ordenada de um item por poll, antes de calcular fingerprint.
- Revisão barata de entradas no metadata existente; polls inalterados não
  recalculam fingerprints. Revisão humana, política, dados e hora acordam o item.
- O hash semântico continua filtrando reassess e a idempotência atual continua
  decidindo materialização. Checkpoint global separado do hash por item.
- Falha do item conserva seu checkpoint bem-sucedido, registra SQLSTATE/etapa,
  aguarda um minuto e cede a vez aos pares. Recuperação conserva histórico.
- Checkpoint global avaliado antes de repetir MY/dependências inalteradas.
- Proposta FIPE com CTE MATERIALIZED e guarda CASE no ramo de monitor confirmado.
- Dois índices de expressão correspondem exatamente à identidade completa
  normalizada; leitura de máximo/monitor idêntica nos 42 MMVs antes/depois.
- Tick recupera apenas a última janela vencida, não todas as perdidas. last_at
  identifica a janela e scanned_at abre a janela operacional de recuperação.
- RPC e Worker preservam SQLSTATE/etapa/duração, sem copiar SQL, mensagens livres
  ou credenciais. Não se aumenta timeout global nem se altera autorização paga.

[ADR](../architecture/decisions/ADR-028L-PLANNER-RECOVERY.md).
Nenhuma fila, tabela, página, aprovação ou controle novo.

## Desempenho

Medições no banco QA; EXPLAIN ANALYZE de poll em transação com rollback e lock
adquirido para evitar confundir retorno imediato por contenção com execução.

| Medição | Antes | Depois observado |
| --- | --- | --- |
| Poll completo service_role | timeout >8000 ms | 2653,518 ms em estado estabilizado |
| Poll durante aquecimento | timeout | 5603,143 ms após índices; amostra intermediária anterior 7420,989 ms |
| SELECT antigo de fingerprints | 3300,087 ms / 141809 shared hits | substituído por seleção limitada/cache |
| Consulta expandida catalog_max de um MMV | 15,369 ms / scan 346 sem vínculo | 1,155 ms / índice de identidade |
| Proposta FIPE de um MMV, função | 130,509 ms | 53,936 ms antes dos índices finais |

São amostras, não p95/p99 de produção. Perfis transacionais demonstraram custos
adicionais em reconcile, dependencies e plano VW; preservaram-se esses contratos.
Após deploy, os logs do próprio Worker registraram polls entre 5523 e 5845 ms
durante aquecimento da nova hora e depois 2763–3782 ms, sem claim elegível.
[Planos e métricas](S28L_HOTFIX_PERFORMANCE.json).
Zero divergências nas 42 propostas FIPE comparadas com a definição anterior.
Zero divergências em máximo/monitor dos 42 MMVs. Cache observado: 29/29 históricos
das marcas ativas avaliados, nenhum reviewReplanError.

## Recuperação real automática

Primeiro novo claim em 24/12 às 14:46:14 BRT. As 24 janelas ativas avançaram para
24/12 às 12h BRT, próxima janela 18h. Não houve comando manual de enqueue/claim/
execução para continuar o pipeline. Benchmarks e fixtures com rollback não
contam como jobs reais.

Treze jobs reais COMPLETED, pela orquestração existente: nove executados pelo
Worker (FIPE e Source Monitor) e quatro observações Price determinísticas
concluídas inline pelo Planner. Fonte e recibos em
[depois](S28L_HOTFIX_AFTER.json); [baseline](S28L_HOTFIX_BEFORE.json).

| Tipo / alvo | Job |
| --- | --- |
| FIPE Jeep Blackhawk | `71e5830f-05a7-46ee-87a8-4bc00936cfb9` |
| FIPE Jeep Série S | `5e97cfd3-5097-4375-94d7-77aaf81a8f51` |
| FIPE BAIC T1 MAX | `dc12801e-cc19-4c4e-87b7-eb2f945b6f4c` |
| FIPE BAIC T1 PRO | `16c0b23a-fb0a-4a48-b888-1bea50882dbe` |
| FIPE BAIC T5 MAX | `22d93e23-a4ea-47d8-9c9f-d7734056ca88` |
| Source Monitor BAIC | `b75bf8d9-f5de-4a7c-94b2-344ac55009b4` |
| Source Monitor Jeep | `75b82b1e-8ef6-47d7-91cb-00dbe37cf43e` |
| Source Monitor Kia | `a5ab9269-c7d7-443c-8bae-212c881a62f3` |
| Source Monitor Volkswagen | `5ff8586d-2660-499b-a43d-426506379e20` |
| Price observação T1 PRO | `55c68398-3af8-4070-b0dd-1e048ab4d2b6` |
| Price observação T1 MAX | `e0809626-eb6f-4056-b572-7925cfe3e508` |
| Price observação Kia Niro EX | `27f41f93-41e6-4347-a718-66301f51e94c` |
| Price observação Kia Niro SX | `4cd0bd74-06d7-41c5-a3dd-8d471c5357ce` |

Source Monitor: BAIC 3 fontes, Jeep 22, Kia 32, Volkswagen 33. Zero alterações
confirmadas nas quatro marcas. Kia mantém uma fonte indisponível (PDF Sorento,
404); não se inventou conteúdo ou mudança para ela.

FIPE: Blackhawk executou uma consulta de anos pelo código confirmado 017106-9,
path /cars/brands/29/models/11915/years, latest 2027. Nenhum ano superior elegível
foi persistido. Série S consultou 23 requests/13 valuations observadas, zero
candidatos novos. BAIC T1 MAX/PRO: uma consulta cada, zero valuations novas;
T5: duas requests, zero candidatos/valorações. Total 28 requests, zero retries,
zero chamadas AI. Contadores de transporte não significam aplicação canônica.

## Auditoria e limites

Política 694 SUPERVISED, não pausada, preservada. Quatro marcas ON e Ford OFF.
Slots e tetos mantidos. Nenhuma autorização paga foi presumida pelo hotfix.

Arrays de reservas antes/depois iguais. As 16 UNKNOWN atuais, total
US$18,451894, permanecem intactas; são o baseline atual, diferente das quatro
UNKNOWN da Sprint 28G. Custo novo US$0, nenhuma reserva nova.

Catálogo BAIC/Kia/Jeep e hash das decisões humanas iguais ao baseline.
Nenhum MY/produto novo ou retroativo. BAIC T1 produtos 1296/1297 permanecem
MY2027, 33 Specs cada (hashes iguais), preços publicados únicos 2808/2809 de
R$129900/R$139900. Os dois jobs Price são observationOnly/published=false,
sem duplicação de preço. T5 MAX continua sem produto/MY, FIPE ou enriquecimento
comprovado: investigação permanece aberta.
As duas observações Kia Niro também são observationOnly/published=false;
não representam publicação de preço ou alteração dos produtos Kia.
Auditoria final: zero MYs, produtos ou findings novos e zero escopos FIPE
duplicados desde o início do hotfix. As 24 janelas ativas foram recuperadas.

PENDENTE: fonte Kia Sorento 404, comprovação T5 e decisões/dependências existentes.
O hotfix não declara esses enriquecimentos concluídos.

## Testes

- 3 testes novos do adaptador: sucesso, SQLSTATE/etapa e ausência de credenciais.
- 30 regressões focadas Worker: monitor FIPE, transporte, ano/versão, fontes e budget.
- SQL 28L forward-only existente: PASS com tabelas temporárias/rollback.
- SQL hotfix: PASS, extraindo o bloco replan da função publicada para harness
  temporário. Exercita falha 57014, progresso de outro item, cache inalterado,
  desbloqueio por política, dedup semântica, retry e conservação de histórico.
  Backlog sintético de mil jobs adicionais produziu apenas uma avaliação cara.
- Typecheck global: 9 tarefas PASS; tipos dos dois pacotes alterados reexecutados.
- Build global: exit 0. Emitiu aviso local EBUSY ao ler plugin ESLint durante
  Next; o lint global não é considerado aprovado.
- Lint global: falha em arquivos core não alterados; lint dos dois arquivos
  pequenos novos/alterados passou.
- pnpm test --concurrency=1: core 1617 PASS / 12 FAIL em 11 arquivos não alterados;
  Turbo interrompeu os pacotes seguintes. Suíte global não está verde.
- format:check: 433 arquivos existentes; formatação dos arquivos novos TS passou.

Logs locais %TEMP%/s28l-{lint,typecheck,test,format-check,build}.log.
Node local 24.18; projeto engine 22. Fixtures e benchmarks são simulados;
os treze jobs acima são a prova de execução real.

## Publicação

Runtime: commit `7328d80757c8e29a072ee26b789f7affdd04d15d`.
Worker QA: deployment `44b916ba-ec8e-4784-9595-9db0ad9cf608`.
Deploy SUCCESS em 24/12 às 15:01:40 BRT. Worker iniciou às 15:01:42 BRT e
recovery retornou IDLE. Verifier Railway
`74105ad6-ff8c-4a26-a56b-a42418eb93d8`: VERIFIED — zero linhas
AGENT_JOB_CLAIM_FAILED ou QA_PLANNER_POLL_FAILED em 120 segundos após publicação,
com comparação ao deployment anterior. Os logs de poll confirmam atividade.
O build remoto incluiu testes novos e a sequência de regressões já homologada.

Supabase QA shfsjyjxmgwnlexmdkcs, migrações:
20261224174610, 20261224175253, 20261224175459 e 20261224175654.
Railway projeto Compra Car QA ebeddc5e-bb68-4fce-96b3-a43bb9e4d387,
serviço agent-worker 0090397d-6b8b-464b-bf7b-9dff89967526.
O ambiente chamado production pertence a esse projeto QA; Production não foi usado.
Web, Scheduler e serviços fora do Worker não foram alterados.

Janela PostgreSQL 14:46:10–14:57 BRT: zero erros 57014 originados por PostgREST.
Logs sintéticos do harness são identificados separadamente e não contam como
falha do Worker. Não se confunde SUCCESS de deployment com execução saudável.
