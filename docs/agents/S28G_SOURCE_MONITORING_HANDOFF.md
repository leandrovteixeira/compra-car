# Sprint 28G — auditoria QA e correção do Watcher Scheduler

Data: 20/12/2026, America/Sao_Paulo. **Entrega parcial; aceite global PENDENTE.**

## Ambientes e preservação

Railway QA: projeto `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`, ambiente interno
`5a264f14-4d5b-465d-a327-32607dcb698e` chamado `production`. Esse nome não é o
projeto Compra Car Production. Banco QA: Compra Car Staging
`shfsjyjxmgwnlexmdkcs`.

Worker QA auditado: `1aafaa0f4d109105b8e7e564d470fc3e62e2b177`, deployment
`1656119d-c518-4c34-88c7-51793963fb7d`, SUCCESS. Scheduler auditado:
`62d12fd4a5db4b3e840f6f6e7b219acd2f4ac9c9`, deployment
`797423e7-f63c-452b-b016-46dc8bf3904c`, CRASHED.

A correção parte da base própria do Scheduler, em worktree isolada. Não mesclar
as bases Web/Worker/Watcher. A pasta principal contém trabalho preexistente e foi
preservada. Não foram alterados Production, Legacy, conteúdo histórico, reservas,
limites ou switches. Consultas de auditoria foram somente leitura.

## 1. Dois CONTENT_CHANGED Jeep

Os eventos e os quatro hashes de cada comparação estão em
[S28G_JEEP_EVENT_AUDIT.json](S28G_JEEP_EVENT_AUDIT.json).

| Evento | URL | Snapshot anterior | Snapshot confirmado |
| --- | --- | --- | --- |
| `97cde16d-676d-47b4-a771-e3bdd624d6d6` | `/br-pt/jeep/press` | `e72ab7f4-f2b0-4d02-94e4-01df706835df` | `b2abd402-5a44-4a50-ae1c-b82ca44c71c8` |
| `5ce6cf82-780a-4c6a-9a24-0099571dc3f2` | `/br-pt/jeep` | `724447cb-f5be-4657-ad97-376b3b9c8b61` | `342053d5-513d-4688-ab17-8a607ddc16dc` |

Ambos passaram por duas observações separadas e foram confirmados em 19/12,
15:00 UTC. Hash bruto e normalizado diferem. Isso não é evidência de preço,
equipamento, versão, modelo ou MY novo. A tabela de snapshots armazena apenas
hashes, status e headers/metadados; não contém HTML, texto ou referência de blob.
Os recibos nos jobs também não contêm os corpos.

As páginas atuais exibem uma campanha Avenger/Marvel datada de 18/12. O release
trata de publicidade e menciona equipamentos e série especial já apresentados.
Isso sustenta **hipótese B (editorial)**, mas não permite reconstruir o diff dos
snapshots. A, C e D não podem ser descartadas apenas pelos hashes. **Classificação
histórica conclusiva PENDENTE** de cópia dos corpos correspondentes aos hashes.
Não houve descarte, rehash, substituição de snapshots nem reprocessamento pago.

Fontes atuais verificadas:

- [Home Jeep](https://www.media.stellantis.com/br-pt/jeep).
- [Press Jeep](https://www.media.stellantis.com/br-pt/jeep/press).
- [Campanha de 18/12](https://www.media.stellantis.com/br-pt/jeep/press/jeep-avenger-ganha-nova-campanha-para-vingadores-doutor-destino).

## 2. Destino dos 24 eventos e handoff

Os 22 FIRST_OBSERVATION de 18/12 são baselines confirmados, todos presentes no
monitor `1823e5d0-9c40-42dc-acd0-61635c7570ae`. Recibo persistido:
`BASELINE_ONLY_NO_MMV_EXTRACTION`, `changed=0`. Não representam 22 mudanças nem
22 pendências de pesquisa paga. O JSON relaciona individualmente IDs, URLs,
snapshots e monitor de origem. `consumed_by_job_id` nulo é compatível com a
exclusão deliberada de FIRST_OBSERVATION no handoff atual.

Os dois CONTENT_CHANGED chegaram ao monitor
`e865ae4e-b2a2-4a13-9093-32d3fb79db3c`, que persistiu `changed=2` e
`EVENTS_PRESERVED_NO_ELIGIBLE_DISPATCH`. A função
`enqueue_ai_jobs_for_source_changes` retorna zero imediatamente quando
`s28Planner.reason=BRAND_SOURCE_MONITOR_ZERO_PROVIDER`. Os seis monitores Jeep
usam esse motivo. **Destino auditado: bloqueio de política, somado à ausência de
conteúdo histórico para classificar relevância.** Não há prova de consumo por
Brand/MMV nem falha de transporte do evento.

A função restante acorda launch-watch e não representa um handoff genérico
Brand → MMV. Remover o bloqueio sozinho não implementaria o requisito e poderia
acordar pesquisa por ruído. **PENDENTE:** classificação semântica persistida,
destino explícito no banco e encaminhamento/replanejamento genérico condicionado
à evidência e às políticas. Este relatório e o JSON são registros de auditoria,
não alterações do estado dos eventos no banco.

## 3. Continuidade e regressão

QA confirmou seis SOURCE_MONITOR Volkswagen e seis Jeep desde 18/12. Nenhum
job downstream novo dessas marcas no período auditado. Nenhum job real foi
disparado nesta auditoria. Não foram criados dados canônicos ou findings.

**PENDENTE:** provar os dois cenários completos (mudança automotiva relevante
avançando o DAG e editorial irrelevante terminando sem downstream), restart real
do Agent Worker e recuperação idempotente do handoff. A suíte de regressão
existente é registrada abaixo; não equivale a essas provas ponta a ponta.

## 4. Scheduler

O SQL deliberadamente retorna zero linhas sem admissão. WATCHER OFF e nenhuma
janela WATCHER estavam presentes no QA auditado. O CLI interpretava `[]` como
recibo inválido. Correção: no-op observável para ausência de admissão ou execução
fora da janela; recibos malformados e falhas SQL continuam erros. Sem alteração
de SQL, agenda, RSS, limites, Gate ou ativação.

Ver [ADR 28G](../architecture/decisions/ADR-028G-WATCHER-SCHEDULER-ADMISSION.md).

## 5. Kia versus BAIC

| Critério no QA | Kia | BAIC |
| --- | --- | --- |
| Identidade canônica | Kia, chave `kia`, ACTIVE | Nenhuma identidade canônica encontrada |
| Aliases cadastrados | Nenhum | Nenhum |
| Brand Connector | ACTIVE, 32 fontes, domínio `kia.com.br` | Nenhum ativo; um finding de proposta sem fontes |
| MMVs | Niro EX; Niro SX PRESTIGE, ambos ACTIVE | 0 |
| Produtos ativos | 2 | 0 |
| MY confirmado | 2027 nos dois MMVs, PY2026 | 0 |
| Vínculo FIPE CONFIRMED | 0 produtos | 0 |
| Specs selecionadas | 0 | 0 |
| Preços públicos vigentes aplicados | 0 | 0 |
| Observações Price | 1 `new_price` | 0 |

Findings sem linha de review (contagem técnica, não deduplicação de casos da UX):
Kia: 83 NEW_MODEL, 54 POSSIBLE_NEW_MMV, 22 AMBIGUOUS_MMV, 1 CONNECTOR_DRIFT,
1 NEW_BRAND_CONNECTOR e 1 NEW_PRICE. BAIC: 1 NEW_BRAND_CONNECTOR.

Kia possui páginas brasileiras de nove modelos e fichas/itens de série em
`kiasiteblob.kia.com.br`. A [página Niro](https://www.kia.com.br/niro) confirma
disponibilidade de preço, códigos e ano/modelo. Não transformar promoção em MSRP
nem confundir ano de produção com MY. Lacunas principais: oito outras famílias
visíveis nas fontes versus catálogo canônico concentrado em Niro; FIPE, Specs e
preço aplicado ainda sem cobertura.

O finding BAIC antigo restringiu pesquisa a `baic.com.br` e não encontrou fonte
automotiva. A pesquisa desta auditoria encontrou
[baicauto.com.br](https://www.baicauto.com.br/),
[Arcfox T1](https://www.baicauto.com.br/veiculos/arcfox-t1) e
[literatura técnica](https://www.baicauto.com.br/servicos/literatura-tecnica).
Portanto, **não é correto concluir ausência atual de fontes brasileiras BAIC**.
O site apresenta T1/T5, versões, equipamentos e dimensões; identidade, domínio e
fontes precisam passar pelo caminho existente de Brand Connector antes do
cadastro canônico. Nenhuma marca/modelo/versão foi criada.

**Recomendação:** Kia como terceiro piloto, pela preferência de produto e menor
distância operacional. BAIC permanece candidata posterior, com descoberta de
domínio oficial a revisar; não está eliminada por falta de fontes.

## 6. Flight Control / configuração

Durante a auditoria, a UX registrou revisão **650 em 20/12 às 17:20:14 BRT**:
KIA ON, VW/Jeep ON, SUPERVISED, não pausado, global_slots=1; Brand/MMV/FIPE ON;
autoRun=true e frequência 2/dia nas três agendas. MY/Spec/Price e WATCHER estão
OFF nos controles globais. As permissões por marca não substituem esses gates.
Não houve escrita de política por esta implementação nem ativação Kia via Codex.

Essa configuração já corresponde à preparação solicitada. **PENDENTE:** observar
a próxima janela natural e confirmar elegibilidade real, conclusão e custo dos
jobs Kia. Não chamar manualmente MMV pago para produzir atividade. Brand/FIPE
não receberam inferência paga homologada por esta entrega.

## 7. Financeiro

Marco financeiro: 09/12/2026 13:38:56.601036 UTC. Após o marco: 1 reserva
COMPLETED, custo real US$0,001445; 4 UNKNOWN, soma US$0,011152. Esses valores
reconciliam o anexo; o total histórico de UNKNOWN é maior e não deve ser
confundido com o recorte pós-marco. Nenhuma reserva foi limpa ou reconciliada.

Revisão 650: limites mês US$10, dia US$0,10 e agente/dia US$0,10, concorrência
global 1. Nenhuma alteração. Não houve chamada OpenAI nesta implementação.

## 8. Verificação, deploy e pendências

- Regressão na base Worker publicada: 4 arquivos, **31 testes passaram**:
  source-monitor, source-monitor-transport, brand-mmv-handoff-job e
  agent-pilot-budget. A primeira tentativa no sandbox falhou com spawn EPERM;
  a execução com permissão de subprocessos passou.
- Scheduler: **18 testes passaram**, em dois arquivos (parser e CLI), incluindo
  recusa de admissão, janela, execução duplicada/restart simulado, QA-only e
  preservação dos erros. ESLint dos quatro arquivos alterados passou.
- `pnpm lint`: falhou em import somente tipo preexistente de
  `scripts/agents/watcher-image-enrichment.ts:1`; nenhum erro nos arquivos do fix.
- `pnpm test`: falhou no core, 9 falhas/1323 passes, antes de alcançar a suíte
  agents. Inclui assertions históricas MMV/spec/replay e timeouts de import;
  nenhum arquivo core foi alterado. Não houve correção dessa dívida fora do escopo.
- `pnpm format:check`: falhou em 233 arquivos existentes, incluindo
  watcher-scheduler-window e watcher-schedule-consumer-cli. O fix foi formatado.
- `pnpm typecheck`: passou, 9 tarefas.
- Prettier direcionado aos quatro arquivos de código/teste: passou.
- `pnpm build`: passou (Next15.5.20, 48 páginas; avisos existentes de `<img>` e
  detecção da raiz da worktree). Host local Node24.18.0; projeto exige Node22.
- Contrato SQL real validado em transação READ ONLY: admissão retornou `[]`,
  WATCHER=false, 97 jobs históricos. Nenhuma escrita de dados.
- Deployment Scheduler QA **SUCCESS**: `229d9caa-a3ae-44b2-bfe8-89e15edaeda8`,
  commit fixado `6e013db44b512987d8befcd81d232ea1a3832823`, branch
  `fix/s28g-watcher-scheduler`. Build remoto inclui os 18 testes e typecheck agents.
  Execução manual do cron concluiu com sucesso em 20:35:48 UTC, fora da janela,
  sem habilitar Watcher. QA passou a 0 serviços com problemas; Web, Agent Worker
  e Watcher AI Worker continuaram online nos deployments anteriores.
  Reconsulta: 97 jobs Watcher, política650, WATCHER=false, KIA=true e Gate ON;
  4 UNKNOWN/US$0,011152 e custo liquidado US$0,001445 preservados.
- Duas inicializações reais do cron em 20:35 e 20:36 UTC concluíram com sucesso;
  atributos dos logs: `status=SKIPPED`, `reason=OUTSIDE_WINDOW`, `writes=0`,
  `aiCalls=0`. Isto prova restart/no-op fora da janela; a admissão negada dentro
  da janela foi coberta pelo CLI mockado e pelo SQL real READ ONLY, não por uma
  execução cron no horário 11/23 UTC.
- Git final: somente os nove arquivos do fix/auditoria foram commitados na branch
  isolada. A worktree Worker permaneceu limpa e as 51 entradas preexistentes de
  status da raiz não foram alteradas. Deploy permanece fixado no commit de código;
  o commit posterior de documentação não inicia novo deployment.
- PENDENTE histórico: corpos anteriores/posteriores Jeep correspondentes aos hashes.
- PENDENTE aplicação: persistência semântica/destinos e handoff relevante genérico,
  descarte fundamentado, replanejamento e recuperação idempotente ponta a ponta.
- PENDENTE operação: janela natural Kia e restart real do Worker sem duplicação.

Essas pendências impedem declarar o critério global de aceite da Sprint 28G
concluído. O fix do Scheduler é independente delas e pode ser publicado em QA.
