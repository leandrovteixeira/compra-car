# BOOTSY — Planner V2: arquitetura e contrato

Estado M4.2A.4: prepara??o operacional certificada em isolamento; C1?C5 encerrados com processos/adapters reais e rollback dos cinco candidatos. QA continua V1/epoch 1, guarda fechada, sem migrations/deploy/corte deste marco. Pacote M4.2B pronto para decis?o separada; [relat?rio e limites](../agents/PLANNER_V2_M42A4_QA.md). As notas dos marcos anteriores abaixo preservam seus pareceres hist?ricos, n?o o estado atual da prepara??o.

Estado M4.2A.3: candidato local integra ciclo no Worker, reconciliação versionada V1/V2, recuperação de admissões e fronteiras factuais. CI funcional passa; formatação histórica permanece pendente. Homologação global continua NO-GO por binários/CAS/rollback, Watcher pré-candidato e intenções manuais ainda incompletos. Nenhuma migration/deploy deste marco em QA; V1/epoch 1 e guarda fechada. Ver [M4.2A.3](../agents/PLANNER_V2_M42A3_QA.md). Não confundir os ensaios SQL com certificação dos cinco binários.

Estado M4.2A.2: nove contratos ensaiados em 34 casos transacionais isolados e 18 regressões, com QA ainda V1/epoch 1 e guarda operacional fechada. Certificação global NO-GO: controlador/materialização e leitor ativo V2 não estão ligados ao runtime, caminhos positivos dos cinco serviços e rollback em epoch novo não estão homologados, e CI Web revelou bloqueios. Ver [certificação](../agents/PLANNER_V2_M42A2_QA.md) e [proposta M4.2B não autorizada](../agents/PLANNER_V2_M42B_EXECUTION_PROPOSAL.md). Nenhum corte foi executado.

Estado M4.2A: fábrica/claim/leases preparados e instalados inativos em QA; bridge de fencing corrige privilégio invoker sem ampliar ACLs. V1/epoch 1 permanece autoridade. [M4.2A](../agents/PLANNER_V2_M42A_QA.md) registra testes, comparação e certificação parcial/NO-GO para M4.2B. Não houve DRAINING/cutover; contratos pagos e adoção operacional ainda exigem certificação.

Estado M4.1: compatibilidade de pesquisa pré-produto e fencing global preparados em QA, com V1/epoch 1 como autoridade única e V2 proibida. O leitor shadow compartilhado foi versionado; os 167 escopos possuem capability e sete contratos legados têm preservação terminal/no-replay, sem equivalência de evidência presumida. Ver [M4.1](../agents/PLANNER_V2_M41_QA.md) e [plano M4.2 não executado](../agents/PLANNER_V2_M42_CUTOVER_PLAN.md). As seções históricas abaixo conservam o diagnóstico original; nenhum cutover foi realizado.

**Sprint 28 · Fase 1 · QA somente · PROPOSTA PARA APROVAÇÃO**

Estado M3: após aprovação da M2, ledger shadow e backfill foram autorizados e implementados em QA. [PLANNER_V2_M3_QA.md](../agents/PLANNER_V2_M3_QA.md) registra contratos físicos, recibos, bloqueios históricos e ensaio isolado. V1 permanece autoridade única; M4/cutover real não executados. As notas abaixo preservam os marcos anteriores.

Estado posterior: M1 aprovada; M2 autorizada e implementada em QA, com eventos transacionais e consumo shadow de metadados. Consulte [PLANNER_V2_M2_QA.md](../agents/PLANNER_V2_M2_QA.md). V1 continua autoridade única; ledger operacional de obrigações, M3 e cutover não foram implementados. A proposta e o diagnóstico abaixo preservam o registro da fase original.

Atualização posterior: a M1 foi autorizada com três ajustes — autoridade única, cobertura antes do produto e convergência sem obrigações órfãs. Sua implementação exclusivamente local/shadow está registrada em [PLANNER_V2_M1_QA.md](../agents/PLANNER_V2_M1_QA.md). A descrição da auditoria abaixo conserva o escopo histórico da Fase 1. Nenhum ledger/outbox, cutover ou deploy foi autorizado pela M1.

**Este documento não implementa o Planner V2.** Nesta fase foram realizadas leituras de código, recibos e catálogos/tabelas de QA. Não foram criadas migrations, alterados código ou banco, executados ticks/claims/preflights mutantes, disparados jobs ou feitos deploys. Production e o diretório Legacy permanecem fora do escopo. A operação autônoma já existente não foi pausada.

## 1. Decisão arquitetural proposta

Adotar **um único controlador de orquestração**, com contrato versionado e um ledger durável de obrigações por entidade e objetivo. Ele reconcilia fatos atuais, evidência, política e resultados de execução, mantendo cada lacuna aberta até existir prova de satisfação ou uma condição explícita de suspensão/recuperação.

O catálogo continua autoritativo para identidades e dados aplicados; Revisões para decisões; o controlador financeiro atual para reservas, uso, exposição e permissões de gasto. O ledger V2 é a fonte autoritativa do **trabalho devido e de seu ciclo operacional**. Cobertura e elegibilidade são uma projeção versionada desses fatos, calculada pelo mesmo contrato para Planner, Worker, administração e métricas.

O V2 não transforma job COMPLETED em cobertura completa, resultado negativo em fato canônico, nem proprietário de uma lacuna em garantia de execução. Também não substitui o orçamento por uma estimativa local.

Recomendação: permanecer no PostgreSQL, contratos e Worker existentes. Não introduzir broker, serviço de dispatch ou Worker separado nesta refatoração. Nomes de registros e mensagens abaixo são **contratos lógicos propostos**, não objetos criados no banco.

## 2. Evidências, escopo e método

### 2.1 Baseline consultado

Captura de entidades: **31/12/2026 00:40:42 UTC**, equivalente a **30/12 21:40:42 BRT**. Inventário iniciado às 00:32 UTC. Consultas ao projeto QA `shfsjyjxmgwnlexmdkcs`.

| Medida                                                           |                             Observação |
| ---------------------------------------------------------------- | -------------------------------------: |
| Produtos ativos das cinco marcas habilitadas, incluindo privados |                                     52 |
| Produtos sem MMV                                                 |                                      8 |
| Com MMV, sem FIPE confirmada                                     |                                     26 |
| Produtos sem MY canônico correspondente                          |                                     35 |
| Produtos sem preço vigente                                       |                                     21 |
| Produtos sem registro de cobertura Spec                          |                                     46 |
| MM ativos no escopo                                              |                                     16 |
| MM ativos sem MMV associado                                      |                                      1 |
| MMVs ativos no escopo                                            |                                     49 |
| MMVs sem MY ativo                                                |                                     32 |
| MMVs sem produto ativo no recorte                                |                                      5 |
| Dependency nodes / edges, em seu universo próprio                |                                80 / 24 |
| Handoffs RESOLVE_MMV_IDENTITY                                    | 7 QUEUED, todos dispatch_enabled=false |

Esses denominadores não são intercambiáveis. Os 35 gaps MY incluem oito produtos sem MMV; os 26 gaps FIPE contam apenas produtos vinculados. O grafo contém candidatos/entidades históricas e não corresponde a 80 veículos. Um MMV pode servir vários MYs/produtos.

Política observada: **701**, hash `c704e2d3a7b96dcb102e15304db660e8`: SUPERVISED, cinco marcas ON, Ford OFF, Generation Classifier OFF, Watcher ON/autoRun OFF/4x ao dia. Daily USD 0.10, Monthly USD 10, limite por agente e concorrência global um permanecem contratos obrigatórios. A captura financeira mostrou 86 reservas históricas, 16 UNKNOWN; isso é estado do runtime existente, não gasto ou alteração produzidos por esta auditoria.

### 2.2 Versões efetivas

Metadados de deployment foram consultados em modo de leitura. O projeto Railway QA é `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`; seu ambiente interno chamado production pertence ao projeto QA.

| Serviço           | SHA efetivo                                | Deployment                             | Estado  |
| ----------------- | ------------------------------------------ | -------------------------------------- | ------- |
| Agent Worker      | `2b3416fc0da1c542c7be019289dea5a29e7a15af` | `69f7a968-82fd-41d4-aabe-c462fc98806c` | SUCCESS |
| Web               | `07ac5427f750c586ac86377d63cf149419652ff6` | `ff031db2-fb51-44f3-a90c-8e4f05fb27ac` | SUCCESS |
| Watcher Scheduler | `54471b2cfa40ef15d537f0d94cc99acc9bdb9454` | `398686d6-4e6b-4011-9895-71bcfd075537` | SUCCESS |
| Watcher Consumer  | `088acc7ad4f4e78a6d0d8b22c3a1a7e07ec5555c` | `27a04855-31b1-4152-9316-f9ce4deaf922` | SUCCESS |

O SHA efetivo é a referência de análise; nome da branch/configuração de origem não prova o conteúdo executado. A proposta não altera essas configurações nem sobrescreve branches de trabalho paralelo.

### 2.3 Método e limites da comprovação

Foram lidas **536 definições de funções públicas**, suas assinaturas/hashes/ACLs e **107 triggers não internos**. Desses triggers, 58 em 30 tabelas estão diretamente ligados às entradas e proteções BOOTSY inventariadas no apêndice; os demais pertencem a domínios adjacentes, inclusive importação e políticas comerciais, e permanecem preservados.

Há 38 definições com INSERT textual em agent_jobs. Isso inclui producers, aplicação inline e cópias de compatibilidade; não significa 38 Planners executando. Um grafo lexical a partir de qa_s28_flight_poll, qa_watcher_schedule_tick, watcher_claim_schedule_job e watcher_finish_schedule_job alcança 193 nomes. Chamadas externas de Worker/Web, triggers e SQL dinâmico ampliam o universo; ausência nesse grafo não prova DEAD_CODE.

As evidências históricas de execução vêm do [aceite final](../agents/SPRINT_28_FINAL_ACCEPTANCE_QA.md) e seus recibos. O inventário anterior de [runtime gates](../agents/RUNTIME_GATES_CONSOLIDATION.md) é contexto, não substitui os hashes atuais. A presente fase não repetiu testes transacionais com gravações nem execução de agentes.

## 3. Arquitetura atual: mecanismos e responsabilidades

### 3.1 Caminhos observados

```mermaid
flowchart TD
  C[Catálogo e intervenções manuais] --> T[Triggers: dirty brands, dependências e eventos]
  W[Watcher Scheduler e Consumer] --> A[Análise Watcher e candidatos]
  A --> H[Recovery e handoff para fontes oficiais]
  T --> P[Flight poll e claim_next_agent_job]
  H --> P
  P --> I[Identidade canônica e reconciliação de produtos]
  P --> D[FIPE e MY: dependency graph e checks]
  P --> S[Spec source plan]
  P --> E[Price, commercial source e paid plan]
  I --> Q[agent_jobs e execução inline]
  D --> Q
  S --> Q
  E --> Q
  Q --> K[Worker ou executor DATABASE]
  K --> F[Gate, reserva, uso e settlement existentes]
  K --> R[Findings, revisões e decisões]
  R --> C
  P --> G[Projeções: cobertura, readiness e estados por agente]
```

### 3.2 Inventário funcional

| Mecanismo atual           | Entradas / registros                                                                                            | Consumidores e efeitos                                                                                                               | Disposição no V2                                                                                                     |
| ------------------------- | --------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------- |
| Comandos canônicos        | qa_register_incremental_identity, qa_canonical_identity_apply, apply_catalog_mmvs, apply_catalog_mmv_model_year | Validam ator, identidade, concorrência; aplicam catálogo; também invalidam planejamento e, em alguns caminhos, materializam trabalho | Preservar validação/aplicação; converter efeitos de orquestração em evento/obrigação sob autoridade única            |
| Triggers de mudança       | qa_legacy_mmv_dirty, qa_autonomy_input_changed, qa_canonical_run_dirty                                          | Dirty por marca, limpeza de checkpoint, progresso por run                                                                            | Captura durável de mudança sem executar planejamento pesado no trigger                                               |
| Dependency graph          | agent_dependency_nodes/edges/events; candidatos FIPE/MY                                                         | READY/BLOCKED/APPLIED e recibos específicos                                                                                          | Preservar fatos/guardas de domínio; adaptar para requisitos reais, sem usar estado do grafo como cobertura universal |
| Handoffs S26/S27          | agent_handoff_tasks/observations e triggers especializados                                                      | RESOLVE_MMV_IDENTITY e ações de Spec; têm lease/retry próprios                                                                       | Migrar/adotar semanticamente no ledger; não ativar dispatch_disabled implicitamente                                  |
| Identidade automática     | qa_canonical_identity_tick, qa_canonical_run_progress                                                           | Percorre findings oficiais com limites, confiança e comprovação; ENSURE idempotente                                                  | Reutilizar regras autorizadas; planejamento não amplia aplicação automática                                          |
| Reconciliação de produtos | qa_legacy_mmv_tick/execute, reconciliations, dependency_checks                                                  | Vincula/revisa identidades existentes, pesquisa FIPE/MY e grava checks                                                               | Adaptador de entidades existentes e produtor de sinais; uma obrigação por objetivo                                   |
| Scheduler e relógio       | qa_s28e_sync/tick/open, qa_s28e_windows, watcher_schedule_jobs                                                  | Janelas por marca/agente; Scheduler e poll avançam relógio; fila RSS separada                                                        | Mesmo calendário e consumidores, com intenção de janela deduplicada e fencing de autoridade                          |
| Poll e claim              | qa_s28_flight_poll → claim_next_agent_job → qa_runtime_claim_ready                                              | Recupera stale, reconcilia, planeja, avalia candidatos e reivindica fila                                                             | Separar reconciliação/admissão de claim; claim limitado ao trabalho materializado e autorizado                       |
| Checkpoints               | qa_s28e_checkpoint, qa_s28l_replan_revision e metadata s28Planner no job                                        | Revisões agregadas e replay por job/etapa                                                                                            | Cursores/versões por entidade e watermark de eventos; checkpoint não prova satisfação                                |
| Spec                      | qa_runtime_spec_plan, runtime-spec-source, qa_runtime_target_state, coverage/observations                       | Jobs de marca, passos por produto e capacidade de fontes verificadas                                                                 | Execução reaproveitada; continuidade/partial e objetivo por entidade explícitos                                      |
| Price                     | qa_price_chain_candidate/preflight/state; commercial-source; official-panel                                     | Investigação, resultado negativo, prova e revisão por produto                                                                        | Separar descoberta, aplicabilidade e publicação; reaproveitar prova comum e dedupe semântico                         |
| Preflight multietapa      | qa_price_my_next_admission, qa_s28j_candidates e wrappers paid_plan                                             | Cursor entre marcas/agentes, elegibilidade e pedidos limitados                                                                       | Política de justiça única e decisão versionada por obrigação                                                         |
| Admission runtime         | qa_runtime_job_lane/contract, qa_runtime_job_state                                                              | NORMAL/LEGACY_COMPATIBILITY, executor, política, agenda, capability e retries                                                        | Preservar controles; usar um contrato compartilhado de decisão e mapeamento explícito de compatibilidade             |
| Execução                  | Agent Worker, executor DATABASE, Watcher Consumer                                                               | Claim/heartbeat, passos, checkpoints e finalização; caminhos normais e pilotos                                                       | Manter serviços; anunciar versões de capability/contrato compatíveis com V2                                          |
| Finanças                  | Flight reserve/gate/finish; budgets, reservations, authorizations, send_decisions, usage                        | Autoriza e registra custo real/UNKNOWN sob locks                                                                                     | Única autoridade financeira continua existente; V2 não cria outro ledger de dinheiro                                 |
| Revisões                  | qa_review_state/actionability/readiness, casos, decisões e arquivo                                              | Distingue atividade histórica, prova atual e ações permitidas                                                                        | Projeção unificada sobre estado reconciliado; conservar decisões e validações                                        |
| Diagnóstico de cobertura  | qa_autonomy_coverage, qa_autonomy_gap_owners                                                                    | Retrato de produtos/etapas com motivo, owner e próxima avaliação                                                                     | Incorporar projeção; ampliar universo e vincular cada gap a obrigação verificável                                    |

Os contratos de compatibilidade priceBatch/fipePilot continuam guardados no lane histórico. A projeção qa_runtime_planning_policy já retira esses metadados do caminho normal. Essa correção permanece válida; não se propõe reativar ou ampliar permissões antigas.

## 4. Diagnóstico comprovado das causas raiz

Distinguir três situações: defeito/coupling de orquestração, limite legítimo de política e ausência real de evidência. O V2 precisa torná-las observáveis, não contorná-las.

| ID  | Evidência verificável                                                                                                                                                                                   | Causa / efeito                                                                                                                                                                      | Contrato V2 que responde                                                                                   |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| E01 | qa_autonomy_reconcile_one parte de products ativos; grava diagnóstico de seis etapas; não insere obrigação/job. Há 1 MM sem MMV e 5 MMVs sem produto ativo                                              | Owner/motivo por produto não garantem execução, nem cobrem entidades anteriores ao produto                                                                                          | Universo tipado + ledger de obrigações, com vínculo de execução ou recuperação                             |
| E02 | qa_legacy_mmv_dependencies ignora um alvo se qualquer job tiver a mesma evidenceVersion, sem restringir esse teste a sucesso                                                                            | Deduplicação de evidência e bloqueio de retry se confundem; um FAILED pode impedir alcançar materialize_work, que possui sua própria lógica de tentativas                           | Separar geração semântica, tentativa e satisfação; decisão única de retry                                  |
| E03 | O ramo PRODUCT_YEAR de qa_price_prev_qa_s28b_stage_proposal exige recibo FIPE concluído com requests>0 ou caminhos específicos de dependência/reuso; o motivo FIPE_FIRST_NOT_RESOLVED continua possível | Um caminho de MY é FIPE-first. Isso não prova bloqueio de todo caminho MY, mas contraria usar prova oficial MY independente como entrada uniforme                                   | Adaptadores de evidência independentes; FIPE é informação possível, não porta obrigatória para pesquisa MY |
| E04 | qa_price_chain_candidate começa por produto ativo + MMV e exige MY canônico; Spec readiness também separa alvos por produto/MY                                                                          | Pesquisa antes de MY/produto e aplicação após MY ficam acopladas em parte dos produtores                                                                                            | Propósito SOURCE_RESEARCH no escopo MMV; APPLY/PUBLISH com prova exata e contrato existente                |
| E05 | qa_s28e_checkpoint agrega MAX de dirty brands, jobs, catálogo, revisões e hora; há retorno antecipado em claim_next_agent_job. qa_s28l_replan_revision também é agregada                                | Checkpoint global não identifica obrigação pendente específica. Atualizações de uma marca podem invalidar outras, enquanto o diagnóstico não oferece um ACK individual de progresso | Facts/version vector por entidade, eventos duráveis e cursores separados de observação                     |
| E06 | qa_autonomy_input_changed invalida marca por INSERT/UPDATE de snapshot; qa_legacy_mmv_dirty usa campos seletivos. Há contratos diferentes para diferentes tabelas                                       | Observação de transporte pode causar replanejamento amplo; os mecanismos de sinalização não têm uma confirmação comum de consumo por objetivo                                       | Separar observação, mudança semântica e fato aplicado; captura atômica e reconciliação idempotente         |
| E07 | RuntimeFailure sugere máximo três e retry em um minuto; política 701 limita FIPE a uma tentativa. Checks também usam uma hora, próxima janela ou infinity                                               | retry_at isolado não é a próxima execução autorizada; ausência de uma composição explícita dificulta recuperação e diagnóstico                                                      | EffectiveRetryPlan com todos os limites, escopo da tentativa e condição de recuperação                     |
| E08 | 7 handoffs estão QUEUED com dispatch_enabled=false; S26 é especializado em PRODUCT_YEAR/POSSIBLE_NEW_MMV e conclusão por UPDATE                                                                         | QUEUED nesse subsistema não significa elegível na fila principal. O handoff especializado não representa toda obrigação do catálogo                                                 | Estado de política explícito e importação dos handoffs sem habilitá-los silenciosamente                    |
| E09 | Price review já usa qa_price_review_contract para official-panel/commercial-source, mas o candidato pago ainda constrói choices.MSRP via panel/quote; commercial-source possui produtor próprio         | Contrato comum de publicação não garante contrato comum de descoberta; capacidade de extração e ausência de preço podem ser confundidas                                             | Envelope comum com verificadores de domínio; capability/outcome específico, sem enfraquecer publicação     |
| E10 | Recibo natural 18h: 66 jobs, 15 chamadas conciliadas e nenhum avanço canônico dos 52 produtos; quatro coberturas Spec CONFIRMED continuam parciais                                                      | COMPLETED, resultado negativo, parcial e objetivo satisfeito são dimensões distintas                                                                                                | AttemptOutcome separado de CoverageSnapshot e SatisfactionReceipt                                          |
| E11 | Janela anterior registrou 16 falhas FIPE 42501 da integração; limites preservados adiaram nova avaliação. As permissões já foram corrigidas                                                             | Fronteira SQL/Worker/role e política precisam ser validadas conjuntamente; teste isolado de função não prova interoperabilidade                                                     | Matriz de compatibilidade de contrato/capability, testes com papel/SDK reais e liveness após falhas        |
| E12 | Cache de revisão decidida deixou estado HUMAN; hotfix atual inclui terminais e a captura final teve zero divergência                                                                                    | Projeção não pode derivar status operacional do finding original ou esquecer transições terminais                                                                                   | Mesmo snapshot reconciliado e revalidação das ações na leitura e na decisão                                |

E11 e E12 são incidentes já corrigidos, preservados como evidência arquitetural. A dependência FIPE residual de investigação Price e a comparação de rótulo legado também já foram corrigidas; o V2 deve conservar esse comportamento. Não se atribui toda lacuna atual a defeito: fonte insuficiente, intervenção humana, budget e configuração são bloqueios legítimos.

A [ADR-028L-PLANNER-RECOVERY](decisions/ADR-028L-PLANNER-RECOVERY.md) registra que fingerprint pesado antes de LIMIT e rollback da transação inteira explicaram timeouts anteriores. Os limites/checkpoints introduzidos depois são requisitos a preservar.

## 5. Invariantes do V2

1. Exatamente uma autoridade de planejamento pode materializar execução automática em QA por vez.
2. Todo gap no universo coberto tem obrigação durável ou isenção explícita e auditável; owner textual não basta.
3. Fatos de catálogo e decisões só mudam pelos comandos/transações autorizados existentes.
4. MM e MMV são identidades comerciais; MY não participa da chave de MMV.
5. Nenhum MY, versão, preço ou vigência é inferido apenas de produto ativo ou rótulo.
6. FIPE, MY, Price e Spec pesquisam em paralelo lógico quando seus próprios requisitos estão satisfeitos. Concorrência física permanece um.
7. Prova para aplicar/publicar permanece mais exigente que autorização para investigar.
8. Reserva, autorização por hash, Gate, UNKNOWN, custo real e limites atuais são obrigatórios para qualquer IA.
9. Reexecução não repete send pago da mesma evidência/purpose; UNKNOWN nunca é convertido em zero.
10. Toda mutação relevante e seu evento de mudança são confirmados na mesma transação, ou o contrato de escrita é recusado antes do cutover.
11. Job concluído sem fato aplicado não satisfaz objetivo de cobertura.
12. Outcome negativo mantém o objetivo aberto, com recuperação e escopo do que foi examinado.
13. Decisões, rejeições, archive e recibos financeiros são preservados. Nenhum caso é arquivado para reduzir contagem de gaps.
14. Checkpoints de processamento e observação não alteram facts_version nem geram sua própria nova obrigação.
15. Toda decisão humana exposta é executável conforme o mesmo contrato no servidor.
16. Campo privado/ativo não equivale a publicado. Criar produto por fluxo autorizado mantém visibilidade existente e não publica preço.
17. Claims e reconciliações são limitados antes do processamento pesado; nenhuma chamada externa ocorre dentro de lock/transação longa.
18. Horário, scope e quota são verificações no instante da admissão/send; um evento de wake-up não é autorização de execução.

## 6. Universo de entidades

| EntityRef lógico   | Identidade / exemplo de escopo                              | Objetivos possíveis                                   |
| ------------------ | ----------------------------------------------------------- | ----------------------------------------------------- |
| BRAND_MARKET       | Marca canônica + mercado                                    | Catálogo oficial de MM, fontes, intake                |
| MODEL              | model_id, sem obrigação de existir MMV/produto              | Descobrir versões comerciais                          |
| MMV                | mmv_id estável, independente de MY                          | FIPE, pesquisa MY, pesquisa Price e Spec              |
| MMV_MY             | mmv_id + model_year comprovado                              | Aplicabilidade de preço/Spec e cobertura do ano       |
| PRODUCT            | product_id associado aos IDs anteriores                     | Vínculo correto, dados aplicados e preço vigente      |
| SOURCE_OPPORTUNITY | Referência provisória de notícia/fonte, antes da identidade | Investigar identidade oficial sem criar SKU por rumor |

O universo é derivado do escopo autorizado, incluindo produtos ativos privados, MM sem MMV, MMV sem MY e MMV sem produto. Ford OFF permanece excluído de novas execuções; seu histórico continua consultável.

Quando um MMV tem MY2026 e MY2027, a descoberta/FIPE da identidade é compartilhada; aplicação de Price/Spec depende do escopo MY comprovado. Novo MY cria ou acorda objetivos do ano, sem criar outro MMV. Produto existente é reutilizado pelo comando canônico se houver associação inequívoca.

Rótulos antigos com ano, motor ou marca abreviada são dados de apresentação/alias. Não autorizar limpeza automática de nomes ou fusão de MMVs por heurística. Duplicidades históricas exigem decisão/migração de dados própria, com preservação dos IDs e vínculos.

## 7. Arquitetura proposta

```mermaid
flowchart TD
  M[Watcher, operador, importação, fonte e relógio] --> D[Comandos e fatos de domínio]
  D --> O[Eventos duráveis / outbox na mesma transação]
  O --> R[Reconciliador V2: fatos, evidência e política atuais]
  R --> L[Ledger de obrigações por entidade e objetivo]
  L --> A[Admissão única + adaptadores existentes]
  A --> Q[Filas existentes: agent_jobs / Watcher RSS]
  Q --> W[Worker e Consumer existentes]
  W --> F[Preflight, reserva e Gate financeiros existentes]
  F --> X[Envio de IA autorizado]
  X --> E[Checkpoints, recibos e outcomes duráveis]
  W --> E
  E --> R
  E --> H[Revisões acionáveis existentes]
  H --> D
  R --> P[Projeção única de cobertura e estado]
  L --> P
```

A seta financeira representa o caminho pago; execução comprovadamente zero-provider grava seu recibo sem reservar IA. O claim antecede a reserva conforme o protocolo financeiro atual; o envio de IA só ocorre após preflight, reserva e Gate. Não há segundo dispatcher.

### 7.1 Responsabilidades

| Componente                   | Responsável por                                                          | Não decide                                                    |
| ---------------------------- | ------------------------------------------------------------------------ | ------------------------------------------------------------- |
| Domínio / comandos atuais    | Identidade, vínculos, aplicação, revisão/publicação atômicas             | Próximo agente por ramificações históricas dispersas          |
| Captura de eventos           | Identificação da mudança e fan-out necessário                            | Elegibilidade financeira ou chamada externa                   |
| Reconciliador único          | Atualizar cobertura/obrigações pelo contrato determinístico              | Publicar MSRP ou alterar orçamento                            |
| Ledger de obrigações         | Trabalho devido, bloqueio, prazo, lease, histórico e prova de satisfação | Verdade de catálogo ou saldo financeiro paralelo              |
| Admissão / scheduler         | Escolher obrigação pronta com justiça, tempo e capacidade                | Promover permissão antiga ou deduzir pagamento por estimativa |
| Controlador financeiro atual | Reserva, exposição, autorização, send e settlement                       | Cobertura de catálogo                                         |
| Worker / Consumer atuais     | Executar capacidade declarada e registrar resultado                      | Escolher dependências ad hoc ou aprovar dado incerto          |
| Verificadores de evidência   | Prova de domínio por scope e versão                                      | Transformar fonte secundária em oficial                       |
| Operador                     | Decisões/inputs de negócio válidos                                       | Resolver códigos técnicos ou abrir batch por job              |
| UI                           | Uma tabela com estado reconciliado e ações válidas                       | Reconstituir estado a partir do motivo original               |

### 7.2 Fronteiras do monorepo

- core: tipos e decisão pura, invariantes e transições testáveis.
- contracts: DTOs versionados entre aplicação, adaptadores e Worker.
- shared: utilitários canônicos já compartilhados; sem acesso a banco ou segredo.
- adapter-supabase: leitura de fatos, persistência, transações, outbox, leases e ponte para finanças/revisões.
- Aplicação/server: autenticação, comandos e coordenação de casos de uso.
- scripts/agents: executor e capabilities, usando adaptadores e contratos.
- ui: projeção de negócio; nenhum acesso direto a tabelas ou regras legadas.

## 8. Contratos lógicos

### 8.1 FactChange

Campos: event_id; command_id/correlation_id; entity_ref; previous/new fact_version; changed_dimensions; origin; occurred_at; scope anterior/novo quando houver relink; referências de prova e ator quando aplicável.

Evento descreve mudança de fato, evidência relevante, política, capacidade, resultado ou tempo. observed_at/heartbeat sozinho não representa nova evidência. INSERT/UPDATE/DELETE autorizado, relink, mudança de atividade, correção, validade e decisão terminal devem ter mapeamento.

Entrega será ao menos uma vez. Consumo e efeitos serão idempotentes. Nunca prometer exactly-once da chamada externa; usar os controles de send e reconciliação existentes.

### 8.2 CoverageSnapshot

Chave: entity_ref + dimensão/atributo + versão da definição de cobertura. Campos: estado, valor conhecido, fatos/provas usados, verificador, completude/denominador, validade, conflitos, evaluated_at e facts_version.

Estados: UNKNOWN, MISSING, PARTIAL, VERIFIED, STALE, CONFLICTING, NOT_APPLICABLE.

NOT_APPLICABLE exige fundamento de domínio; ausência de fonte não o justifica. Spec CONFIRMED com razão parcial representa campos comprovados, não Spec completa. Se o conjunto de campos exigidos não estiver definido, o denominador é desconhecido; não exibir 100%.

Preço publicado expirado continua no histórico e produz cobertura atual MISSING/STALE. Nova condição comercial não altera retroativamente uma decisão válida no período anterior.

### 8.3 EvidenceEnvelope

Contrato comum de transporte/proveniência, com verificadores específicos por domínio:

| Dimensão    | Conteúdo obrigatório quando pertinente                                            |
| ----------- | --------------------------------------------------------------------------------- |
| Identidade  | IDs canônicos, modelo/versão, scope e aliases comprovados                         |
| Origem      | URL/documento autorizado, autoridade real, método e cadeia de obtenção            |
| Integridade | Snapshot imutável, digest SHA-256 e ligação ao trecho/segmento                    |
| Semântica   | Versão semântica separada de ID de captura/HTTP304                                |
| MY          | Conjunto de anos aplicáveis e fundamento; desconhecido não significa todos        |
| Price       | Valor/moeda, versão exata, vigência, condições, segmentação por trim              |
| Spec        | Atributo/dicionário, valor/unidade, versão/MY e origem de herança                 |
| FIPE        | Código, descrição, MY/período de referência, fonte e decisão correspondente       |
| Execução    | Job/run, capability/contrato e recibos financeiros se houve IA                    |
| Verificação | verifier_id/version, valid_at, covered_scope, lacunas/conflitos e prova utilizada |

official-panel e commercial-source são adapters para a prova comercial existente. Página de condições pode ser válida sem ser MODEL_PAGE. Múltiplos preços numa página exigem segmentos por versão; condições BEV45 não provam BEV58. Promoção oficial elegível conserva todas as condições e vigência.

Parallelum permanece fonte secundária. Referência oficial apresentada pelo operador é evidência adicional com proveniência própria. O V2 não pressupõe serviço oficial FIPE integrado nem propõe scraping incompatível com suas condições de acesso.

### 8.4 PlannerDecision

Entrada: entity_ref, facts_version, EvidenceEnvelopes/verdicts, policy_version, tempo, capacidades, obrigações/tentativas anteriores, decisões e visão financeira atual.

Saída versionada: coverage; work_required; goal/purpose; prerequisites; blockers; recovery_conditions; next_assessment_at; effective_retry_plan; capability; financial_class; actionability; evidence/facts revisions e motivos de negócio.

É uma decisão de planejamento, não uma autorização monetária. ELIGIBLE ainda exige o preflight financeiro atual no momento adequado.

O mesmo contrato deve ser consumido por Planner, claim/Worker, projeção e métricas. Não duplicar regras em componentes React, polling, checklists de fabricante e funções de permit. Validadores de aplicação/publicação mantêm autoridade própria.

### 8.5 PlannerObligation

Ledger lógico recomendado, nome físico a decidir na Fase 2:

- obligation_id e goal_key estáveis;
- entity_ref e objetivo verificável;
- purpose e predicate/version de satisfação;
- generation, facts/evidence revisions e policy_evaluated_version;
- estado, blockers, owner, prioridade/aging;
- next_assessment_at, recovery_conditions e janela relevante;
- checkpoint/frontier de trabalho parcial;
- execution_job_id, attempt_id e lease/fencing quando existir execução;
- review_refs, outcome_refs e satisfaction_receipt;
- referências herdadas de handoff/job/check antigo;
- revisão para compare-and-swap e histórico de transições.

Não incluir policy_version ou versão do Planner como motivo suficiente para repetir trabalho pago. Uma revisão de regra pode revalidar recibos existentes sem outra chamada ao modelo.

Cada obrigação aberta precisa de: execução vinculada válida; ação humana executável; bloqueio com condição concreta de recuperação; ou estado READY vencido dentro do prazo de admissão. Fora dessas condições há incidente de progressão.

### 8.6 ExecutionAttempt e Outcome

Attempt é uma realização da obrigação, vinculada ao job atual e à versão congelada do pedido. Outcome diferencia:

- dado aplicado com prova;
- proposta revisável com ações disponíveis;
- cobertura parcial com continuidade;
- evidência insuficiente;
- identidade ambígua;
- fonte indisponível;
- budget negado;
- timeout/infraestrutura;
- incerteza financeira.

COMPLETED preserva o significado do executor atual. PRICE_NOT_FOUND encerra a tentativa examinada, mas o objetivo “preço vigente confirmado” continua aberto. O mesmo vale para Spec parcial e consulta FIPE sem correspondência.

### 8.7 SatisfactionReceipt

Uma obrigação só alcança SATISFIED com referências aos fatos/decisões atuais que satisfazem seu predicado. Exemplo: vínculo canônico confirmado ou preço vigente aplicado ao scope correto. “Run terminou”, “URL respondeu 200” e “há owner” não são provas suficientes.

O recibo registra entity/facts revision, cobertura satisfeita, origem/decisão e momento. Expiração ou mudança relevante cria nova geração de necessidade; não reescreve o recibo nem a decisão histórica.

### 8.8 Authority e compatibilidade

PlannerAuthority lógico: ambiente, modo V1/DRAINING/V2, epoch, contrato mínimo e revisão de CAS. Só um controlador pode materializar trabalho automático.

Leases e pedidos carregam epoch e versão de obrigação. Claim, admissão e Gate verificam a autoridade pertinente; um processo antigo não pode continuar criando jobs depois do corte. Settlement de uso real já autorizado continua aceito, mesmo de uma execução de epoch anterior.

Esses campos são proposta. Não existem novos registros/fences implantados por esta fase.

## 9. Estados e transições

### 9.1 Estado da obrigação

| Estado                  | Significado                                                   | Condição de saída                              |
| ----------------------- | ------------------------------------------------------------- | ---------------------------------------------- |
| NEEDS_ASSESSMENT        | Fato/evento novo precisa de reconciliação                     | Decisão atual persistida                       |
| READY                   | Trabalho devido e requisitos atuais satisfeitos               | Admissão ou bloqueio revalidado                |
| DISPATCHED              | Projeção de execução vinculada na fila                        | Claim válido ou recuperação/replanejamento     |
| RUNNING                 | Lease e execução válidos                                      | Outcome/recibo/checkpoint                      |
| WAITING_DEPENDENCY      | Fato canônico realmente necessário ausente                    | Fato/decisão correspondente                    |
| WAITING_EVIDENCE        | Falta prova/fonte aplicável                                   | Fonte nova, complemento ou refresh elegível    |
| WAITING_HUMAN           | Ação de negócio disponível e válida                           | Decisão atômica ou mudança que invalida a ação |
| WAITING_SCHEDULE        | Política limita o momento                                     | Próxima janela real                            |
| WAITING_BUDGET          | Controlador financeiro negou capacidade                       | Capacidade financeira/recibo conciliado        |
| WAITING_CAPABILITY      | Executor/adaptador necessário indisponível                    | Capability compatível implantada               |
| WAITING_POLICY          | Pausa, agente/marca ou scope desabilitado                     | Alteração autorizada de política               |
| RETRY_WAIT              | Falha recuperável, ainda sob limites                          | Prazo e condições efetivos satisfeitos         |
| RECONCILIATION_REQUIRED | Send/uso incerto impede repetição                             | Evidência financeira conclusiva                |
| SATISFIED               | Predicado de cobertura satisfeito                             | Novo fato/expiração gera nova necessidade      |
| SUPERSEDED              | Outro scope/identidade substituiu legitimamente este objetivo | Histórico retido e sucessor identificado       |

Falha é resultado de attempt, não desaparecimento da obrigação. Ao esgotar tentativas, registrar espera pela próxima condição permitida; não manter READY em loop nem usar infinity sem recovery/alerta.

PARTIAL é cobertura, não desculpa para finalizar uma obrigação de completude. Pode coexistir com READY para continuar um cursor ou WAITING_EVIDENCE.

Uma prova manual independente pode satisfazer cobertura enquanto um custo anterior permanece UNKNOWN. A obrigação financeira de reconciliação continua aberta; nunca descartar a exposição junto com a obrigação de catálogo.

### 9.2 Revisão na UX existente

| UX           | Critério                                                                      |
| ------------ | ----------------------------------------------------------------------------- |
| INVESTIGANDO | Agente/processamento/evidência/identidade/MY pendente; sem decisão disponível |
| AGUARDANDO   | Há pelo menos uma ação de negócio segura e executável                         |
| RESOLVIDO    | Decisão aplicada ou resolução comprovada; histórico preservado                |

Manter uma tabela, filtros e componentes existentes. Exibir identidade, valor quando houver, vigência, fonte e ações; condições completas recolhidas. Códigos, epochs e leases são internos.

O status é derivado do contrato reconciliado e dos fatos atuais. A API de decisão revalida fingerprint, revisão e aplicabilidade. Rejeitar uma sugestão não prova que a lacuna do veículo foi preenchida. Uma fonte alterada após decisão pode criar nova necessidade, conservando a decisão anterior.

## 10. Elegibilidade independente por agente

| Agente / objetivo   | Requisitos para investigar                                | Prova para aplicar                                                                | Dependências artificiais proibidas                                              |
| ------------------- | --------------------------------------------------------- | --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| MM / Brand          | Marca/mercado autorizados e oportunidade/fonte            | Identidade de modelo oficial conforme regra atual                                 | Exigir MMV, MY, produto ou preço para cadastrar MM                              |
| MMV                 | MM conhecido ou resolvível, evidência comercial de versão | Identidade comercial inequívoca; revisão se ambígua                               | Exigir MY/FIPE ou criar MMV por MY                                              |
| FIPE                | MMV canônico ou resolução de identidade antes da consulta | Correspondência verificada conforme política atual                                | Exigir preço/Spec ou todos os MYs para iniciar                                  |
| MY                  | MMV e possibilidade de obter prova de ano                 | Ano-modelo comprovado/revisado, não ano civil inferido                            | Exigir previamente consulta FIPE quando outra fonte válida existe               |
| Price research      | MMV e fontes permitidas; MY/produto podem estar pendentes | Resultado de pesquisa pode ser parcial/negativo                                   | Exigir Spec, FIPE ou produto apenas para procurar evidência                     |
| Price apply/publish | Scope de versão/MY e associação corretos                  | Contrato comercial existente completo, vigência, integridade e decisão autorizada | Usar produto ativo como prova de aplicabilidade; transferir preço entre versões |
| Spec research       | MM/MMV e fonte técnica, com scope conhecido               | Campos coletados permanecem observações até validação                             | Exigir Price/FIPE para procurar fonte                                           |
| Spec apply          | Associação canônica e scope técnico/MY aplicável          | Dicionário, fonte, unidades e aprovação/regra atual                               | Copiar atributos para MY/trim não comprovado                                    |

Permitir pesquisa não implica que todos os adapters atuais já suportem MMV sem produto. Na Fase 2, anunciar capability de SOURCE_RESEARCH por scope, reutilizando Source Monitor e o Worker existentes. Onde houver dependência técnica de product_id, adaptar/versionar o contrato ou registrar WAITING_CAPABILITY. Não enviar um pedido incompleto ao handler antigo nem simular um produto.

Após MMV confirmado, FIPE, MY e pesquisas Price/Spec podem ser objetivos irmãos. Após MY confirmado, Price/Spec do ano tornam-se elegíveis sem aguardar FIPE entre si. Evidência FIPE pode contribuir para MY, mas sua autoridade real e regras de aceitação permanecem explícitas.

## 11. Eventos e retomada automática

| Mudança                                    | Reconciliação mínima                                                                          |
| ------------------------------------------ | --------------------------------------------------------------------------------------------- |
| Watcher detecta oportunidade               | Registrar observação; investigar fonte oficial; resolver MM/MMV sem criar identidade de rumor |
| MM criado/alterado                         | Descoberta de MMV do modelo; conservar MM sem versões como entidade válida                    |
| MMV criado/confirmado                      | Objetivos FIPE, MY e pesquisa Price/Spec independentes                                        |
| FIPE proposta/confirmada/rejeitada         | Estado FIPE, revisão e possíveis evidências MY; não bloquear Price/Spec por ausência de FIPE  |
| MY confirmado/adicionado/corrigido         | Scope MMV_MY, produto existente/novo pelo comando autorizado, Price e Spec do ano             |
| Produto vinculado/revinculado              | Associação a objetivos existentes; invalidar escopo antigo corretamente, sem duplicar MMV     |
| Preço manual/decidido/expirado             | Reavaliar cobertura de preço e eventual monitoramento; Spec continua independente             |
| Spec parcial/aplicada/rejeitada            | Reavaliar campos faltantes e prova; Price continua independente                               |
| Fonte nova/alterada/contraditória          | Verificar semântica, scope e validade; reabrir objetivos afetados                             |
| Decisão humana                             | Registrar fato/decisão e evento atômico; acordar próximos objetivos                           |
| Budget liberado/UNKNOWN conciliado         | Reavaliar obrigações financeiras pertinentes; não criar nova evidência fictícia               |
| Janela/capability/política                 | Reavaliar o que estava esperando essa condição                                                |
| Importação/correção/inatividade autorizada | Mesmo contrato de evento, mantendo histórico e escopo anterior                                |

**Intervenção manual:** gravação válida e evento na mesma transação; o operador recebe o recibo de negócio existente. O reconciliador acorda automaticamente. Não há botão “rodar Planner” nem pedido de autorização de IA por job.

Backfill/anti-entropia garante convergência para escritas antigas que antecedem os eventos. Ele compara fatos e obrigações de forma limitada, com cursor; não substitui a captura atômica por varredura pesada a cada poll.

HTTP304, timestamp de captura ou refresh sem mudança semântica não reabrem send pago. Expiração reavalia a validade deterministicamente; buscar nova campanha é nova pesquisa rastreável.

## 12. Execução, orçamento, retries e concorrência

### 12.1 Fluxo autorizado

1. Reconciliar fato/evidência e persistir obrigação/generation por CAS.
2. Selecionar READY devido, respeitando prioridade, aging e justiça entre marcas/agentes.
3. Verificar autoridade, scope, policy, agenda, capability e execução já existente.
4. Tentar extração/reuso determinístico oficial antes de IA.
5. Para IA necessária, preparar pedido limitado e congelar hash/envelope/custo máximo.
6. Materializar a projeção de execução e efetuar claim válido no Worker existente, sob concorrência global um, lease e epoch. Isso ainda não autoriza IA.
7. Usar o controlador financeiro atual para preflight, reserva atômica e autorização do pedido congelado.
8. Revalidar o Gate imediatamente antes do envio de IA; executar e registrar checkpoint de resposta/usage antes da aplicação de domínio.
9. Conciliar custo real ou UNKNOWN no ledger atual.
10. Registrar outcome/evento durável e reavaliar cobertura, revisão e próximos objetivos.

O componente de admissão faz a pré-checagem pertinente antes de enfileirar e repete a validação decisiva na reserva/Gate após claim. Uma pré-checagem de budget disponível não é reserva nem autorização. O protocolo zero-provider permanece separado e não pode ocultar chamadas de IA.

### 12.2 Retry efetivo

O próximo momento autorizado resulta da composição de: backoff, cooldown compartilhado da fonte, agenda, limites por janela/evidência, capacidade e estado financeiro.

Registrar separadamente contadores de reconciliação, entrega/infraestrutura, fonte e send pago. A semântica exata do consumo de maxAttempts é decisão de aprovação; **até lá, aplicar o limite mais restritivo existente**. O default de três do runtime não amplia maxAttempts=1 da política 701.

| Situação                                      | Recuperação                                                                          |
| --------------------------------------------- | ------------------------------------------------------------------------------------ |
| Budget negado antes do send                   | WAITING_BUDGET; capacidade/evento financeiro ou próxima avaliação permitida          |
| Fonte indisponível/rate limit                 | Cooldown de fonte compartilhado entre marcas e retry sob política                    |
| Falta de evidência                            | Nova fonte/complemento ou refresh elegível; sem repetir IA idêntica                  |
| Ambiguidade solucionável por humano           | Revisão simples com escolhas e prova; sem etapa técnica                              |
| Timeout antes de envio comprovado             | Retry somente se comprovadamente não enviado e limites permitirem                    |
| Send sem usage conclusivo                     | UNKNOWN e RECONCILIATION_REQUIRED; nenhuma repetição automática                      |
| Resposta com uso conhecido, dado insuficiente | Settlement real + objetivo aberto esperando evidência                                |
| Infraestrutura/permissão                      | Estado específico, alerta e retomada sob limites; não mascarar como ausência de dado |
| Parcial com cursor/frontier                   | Continuação limitada, preservando o que foi processado                               |

next_assessment_at é reavaliação, não promessa de nova chamada paga. Quando só existe condição externa, publicar essa condição; não inventar horário de execução.

### 12.3 Idempotência

Separar cinco chaves:

| Chave                      | Papel                                          |
| -------------------------- | ---------------------------------------------- |
| command/event key          | Replay de gravação/notificação                 |
| goal key                   | Um objetivo por entidade/scope/predicado       |
| semantic work key          | Evidência e propósito materialmente relevantes |
| attempt/lease key          | Uma entrega específica, recuperável            |
| request hash + job/reserva | Pedido exato autorizado e um send pago         |

Nova versão de Planner, novo snapshot ID ou novo dia não apagam um send anterior. Mudança de texto de apresentação não cria novo objetivo comercial. Revalidar recibo existente antes de abrir nova execução. Rejeição repetida e novo evento idêntico não criam findings/revisões duplicados.

### 12.4 Leases, transações e performance

- Claims atômicos e SKIP LOCKED distribuem registros; não aumentam a concorrência econômica.
- Não segurar lock de obrigação enquanto chama finanças, rede ou extração pesada.
- Preservar ordem de locks das rotinas financeiras atuais. Persistir recibo financeiro e evento de resultado de modo consistente; reconciliar a obrigação em transação curta posterior.
- A captura/checkpoint do uso real precede falha possível de validação/aplicação. Retry de persistência não repete HTTP.
- Materialização/claim usam vínculo único de execução ativa por obrigação; evento atrasado não cria segundo job.
- Lease vencido não comprova que o provedor não foi chamado. Conferir checkpoint, send e reserva antes de recuperar.
- LIMIT/cursor antes de fingerprint, gzip, extração e verificadores pesados; manter isolamento por alvo e backpressure.
- Frontier de fonte é trabalho restante persistido, não apenas contador. Retomar URLs/segmentos permitidos com quotas e checkpoints.
- Reconciliador de anti-entropia e supervisão de órfãos são do mesmo controlador; não constituem outro Planner.
- Não aumentar statement_timeout global para encobrir planejamento pesado.

A integração transacional dos eventos de resultado com as rotinas financeiras precisa de teste de crash antes do cutover. O desenho deve usar o recibo/checkpoint atual e captura durável; não criar um segundo contabilizador nem permitir perda de custo quando domínio rejeita a evidência.

## 13. Projeção unificada e métricas

Uma projeção de entidade expõe: identidade, cobertura por dimensão, obrigação corrente, último resultado, bloqueio, próxima avaliação/condição e ação humana disponível.

Sua versão deve indicar facts_version, evidence_revision, policy_version, verifier_version e evaluated_at. Se a leitura estiver atrasada, revalidar ação ou apresentar INVESTIGANDO; nunca habilitar aprovação com prova velha.

### Métricas obrigatórias

| Grupo       | Medidas                                                                                    |
| ----------- | ------------------------------------------------------------------------------------------ |
| Universo    | MM, MMV, MMV_MY e produtos no escopo, ativos privados incluídos                            |
| Cobertura   | MISSING/PARTIAL/VERIFIED/STALE/CONFLICTING por dimensão e marca                            |
| Liveness    | Obrigações abertas sem job, bloqueio válido ou avaliação devida; idade e watermark         |
| Agente      | Elegíveis, admitidos, tentados, resultados úteis, negativos e dados efetivamente aplicados |
| Revisão     | Ações executáveis, decisões aplicadas, rejeições e divergência de projeção                 |
| Fonte       | Freshness, fronteira restante, falhas/cooldown, evidência nova e mudanças semânticas       |
| Finanças    | Máximo reservado, uso conciliado, PENDING/UNKNOWN, negações e custos por alvo/agente       |
| Justiça     | Espera por marca/agente e READY vencido com capacidade disponível                          |
| Performance | Duração por fase, claim, timeout, backlog e continuidade parcial                           |

“Órfão” deve ser uma consulta de invariantes, não ausência de owner. Exemplo: gap confirmado sem obrigação; READY vencido sem tentativa de admissão; RUNNING sem lease válido/recuperação; WAITING_* sem condição de saída; resultado sem reconciliação; evento sem avanço de watermark.

Proposta de SLO a aprovar/medir: reconciliação de metadados p95 até 2s e p99 abaixo de 5s, dentro do deadline atual de 8s; mudança/evento refletido operacionalmente em até 60s no cenário QA acordado. Tempo até execução depende da fila, duração e concorrência um: não prometer execução de todos os alvos em 60s. READY deve receber decisão de admissão quando houver capacidade; espera legítima precisa ser atribuída.

## 14. Migração incremental em QA, com uma autoridade

**Todas as etapas abaixo são futuras e dependem de aprovação.**

| Etapa                                  | Autoridade ativa | Entrega / condição de avanço                                                                                                |
| -------------------------------------- | ---------------- | --------------------------------------------------------------------------------------------------------------------------- |
| M0 — contrato e inventário             | V1               | Aprovar este desenho; fechar matriz de entrada, producers, compatibilidade e políticas                                      |
| M1 — decisão pura e adapters           | V1               | Implementar tipos/avaliação determinística e adapters; comparação shadow somente leitura, sem jobs/claims/aplicação V2      |
| M2 — captura durável e compatibilidade | V1               | Instrumentar eventos, validar todas as escritas, versões de clientes e recibos; V2 ainda não materializa trabalho           |
| M3 — backfill e ensaio                 | V1               | Cobrir universo completo, correlacionar jobs/decisões/reservas existentes, fechar watermark e ensaiar corte/rollback        |
| M4 — corte global                      | DRAINING → V2    | Suspender novas admissões V1, drenar/adotar execuções, trocar autoridade por CAS/epoch; comprovar fencing em todos os roots |
| M5 — operação natural                  | V2               | Observar quatro janelas/24h, cinco marcas, cobertura/liveness, finanças e ações humanas                                     |
| M6 — consolidação                      | V2               | Desativar apenas entrypoints de orquestração antigos aprovados; manter histórico/compatibilidade necessários                |

Shadow calcula e compara decisões; não reserva, enfileira, reclama ou aplica nada. “V2 para Price, V1 autônomo para os outros” não é estratégia de corte permitida. Adapters de agentes podem evoluir incrementalmente sob o controlador único; não reativar seus Planners locais.

### 14.1 Precondições do corte

1. Todos os produtores de jobs, inclusive triggers e RPCs manuais, respeitam autoridade.
2. Catálogo/manual/importação/publicação/decisão possuem evento durável correspondente.
3. Clientes/Worker/Consumer aceitam o contrato/capability homologado.
4. Jobs antigos têm classificação: terminal, em execução, queued adotável ou incompatível aguardando resolução.
5. Reservas PENDING/UNKNOWN e sends estão correlacionados e protegidos contra repetição.
6. Backfill não marca SATISFIED por job COMPLETED; compara fatos e prova.
7. Projeção e métricas conseguem explicar todos os gaps, inclusive entidades sem produto.
8. Rollback foi ensaiado com novos eventos/decisões e sem reset de dados.
9. Policy 701, budgets, marcas, agenda, catálogo, archive e histórico têm recibos de preservação.

APIs que hoje retornam job obrigatório precisam de estratégia explícita de compatibilidade. Não fabricar um job ou UUID para manter formato, nem fazer uma gravação canônica válida depender de planejamento pesado síncrono. Adaptar os efeitos internos e, quando necessário, versionar clientes/contratos antes do corte.

### 14.2 Adoção de trabalho histórico

Conservar IDs de jobs, decisões, reservas e recibos. Mapear handoffs/checks/caches para obrigações com proveniência. Os sete handoffs com dispatch desabilitado entram como espera por política, não como autorização nova.

Execução já enviada mantém settlement/checkpoint original. UNKNOWN conserva obrigação financeira específica. Job queued sem envio só é adotado após nova avaliação de autoridade e compatibilidade, sem nova reserva duplicada. Registros originais permanecem consultáveis.

Eventos recebidos durante backfill/corte são retomados por watermark; backfill não exige congelar ou apagar o catálogo.

## 15. Rollback proposto

1. Suspender novas admissões do controlador ativo por fence de migração, preservando a configuração financeira/Flight escolhida.
2. Drenar ou adotar explicitamente jobs em execução; receber checkpoints e conciliar uso real.
3. Não repetir, cancelar sem prova ou liberar exposição UNKNOWN por causa do rollback.
4. Confirmar que a versão V1 de retorno entende a ponte de eventos/fencing preparada para a migração.
5. Reconstruir a visão V1 a partir dos fatos e eventos posteriores ao corte; não restaurar snapshot de catálogo/histórico.
6. Trocar autoridade por CAS para novo epoch V1; processos V2 antigos ficam impedidos de admitir/claim/send.
7. Manter ledger/eventos V2 como histórico inativo de orquestração e reconciliar continuidade pelo único controlador ativo.
8. Validar zero dupla admissão/send/publicação, política/budget preservados e gaps ainda visíveis.

Rollback técnico não desfaz decisões humanas ou preços legítimos aplicados durante o V2. Reversão de negócio exige os comandos existentes e autorização própria. Migrations futuras terão guards de assinatura/hash e restauração compatível; nenhuma migration é fornecida nesta fase.

## 16. Plano de testes e critérios de aceite

Os testes abaixo são **planejados**, não executados nesta Fase 1.

| Cenário                                    | Resultado exigido                                                                      |
| ------------------------------------------ | -------------------------------------------------------------------------------------- |
| MM sem MMV/produto                         | Obrigação MMV durável, sem MY/FIPE artificiais                                         |
| MMV sem MY                                 | FIPE e pesquisas MY/Price/Spec independentes; aplicação bloqueada sem prova necessária |
| MMV com vários MYs                         | Identidade única; scopes, evidência e associação de cada ano preservados               |
| Produto ativo privado / MMV existente      | Incluído no universo e reuso sem publicação automática                                 |
| MMV/FIPE/MY/preço/Spec/decisão alterados   | Evento e reconciliação de todos os objetivos afetados, sem botão de Planner            |
| Mesma evidência repetida                   | Nenhum send/review/publicação duplicado; resultado anterior reutilizado                |
| Nova evidência após resultado negativo     | Nova avaliação e execução somente se devida/autorizada                                 |
| Evidência alterada após decisão            | Histórico conservado, nova necessidade corretamente identificada                       |
| Fonte multiversão/promoção/expirada        | Segmentação, condições e validade exatas; nenhuma transferência entre trims            |
| Evidência adulterada/FIPE como MSRP        | Recusa pelo mesmo verificador de domínio                                               |
| Spec parcial/campo não aplicável           | Contagens/escopo corretos, continuidade visível, sem falsa conclusão                   |
| Budget indisponível                        | WAITING_BUDGET específico; ausência de send; retomada quando admissível                |
| UNKNOWN / perda de resposta                | Exposição preservada, captura recuperável e nenhum novo POST automático                |
| Dois Workers/duas decisões                 | Um claim/send/aplicação válido; concorrente stale recusado sem perder recibos          |
| Falha parcial/crash por fase               | Retomada por lease/checkpoint/outbox; efeito idempotente                               |
| Cinco marcas e prioridade desigual         | Justiça observável, sem starvation sob capacidade disponível                           |
| Quatro janelas / relógio atrasado          | Política preservada; janela expirada não reabre por scanned_at recente                 |
| RSS de janela antiga                       | Dedupe; cobertura CURRENT_FEED_ONLY explícita quando não há arquivo                    |
| SQLSTATE 57014 / indisponibilidade DB      | Limites antes do trabalho pesado; progresso parcial e recuperação                      |
| Cutover e rollback sob escrita concorrente | Apenas uma autoridade; nenhuma lacuna, evento ou reserva perdido                       |
| Role real via SDK/PostgREST                | Mesmas permissões de produção do serviço QA; helpers privados protegidos               |
| Endpoints/flags históricos                 | Permits antigos não ampliados; nenhum producer paralelo escapa ao fence                |

### Aceite mensurável da implementação futura

- Zero gaps sem obrigação/isenção fundamentada no universo MM/MMV/MY/produto.
- Zero READY vencido sem admissão/espera explicada quando capacidade estiver disponível.
- Zero duas autoridades materializando trabalho, inclusive durante crash/corte/rollback.
- Zero send duplicado e zero perda/reclassificação indevida de UNKNOWN.
- Zero aprovação habilitada sem pré-requisitos e zero publicação duplicada/incerta.
- Cobertura parcial/negativa separada de aplicação, por marca e agente.
- Toda mutação autorizada dos tipos previstos comprovadamente acorda a reconciliação.
- Evidência real de QA nas cinco marcas, quatro janelas e recibos operacionais/financeiros; simulações não substituem essa observação.
- Para cada célula marca/agente: elegíveis, processados, dados aplicados, bloqueio e próxima ação. Sem fonte/ação elegível, registrar limite da prova e pendência; não fabricar sucesso.
- Typecheck, build, lint, testes e format aplicáveis executados na implementação; falhas preexistentes identificadas.
- Rollback e ausência de alterações em Production/Legacy comprovados.

## 17. Riscos e mitigação

| Risco                                            | Mitigação / limite residual                                                          |
| ------------------------------------------------ | ------------------------------------------------------------------------------------ |
| Ledger novo virar outro cache divergente         | Escritor único, versões de fatos, predicado de satisfação e auditoria de invariantes |
| Producer legado escapar ao corte                 | Inventário de INSERT/RPC/trigger; fence e testes negativos antes de ativar V2        |
| Alterar inadvertidamente finanças                | Reusar controlador/ledger; contratos e recibos congelados; testes de crash/UNKNOWN   |
| Dupla escrita de handoffs e obrigações           | Ponte somente de compatibilidade/projeção, sem segundo dispatcher                    |
| Outbox incompleta para escrita/importação direta | Inventariar mutações e bloquear corte enquanto houver caminho não capturado          |
| Backfill pesado / locks / 57014                  | Keyset/cursor, índices propostos após medição, lotes limitados e transações curtas   |
| Mudança semântica confundida com captura/ruído   | Digests separados e reuso de prova; avaliar diferenças relevantes de domínio         |
| Escopo legado com MY no rótulo                   | IDs estáveis, alias validado e revisão de duplicidade; nenhuma fusão heurística      |
| Rejeição ou arquivo esconder gap                 | Goal de cobertura permanece; decisão histórica e tratamento da sugestão separados    |
| Fonte indisponível ou restrita                   | Estado e recuperação explícitos; fonte autorizada/complemento manual, sem bypass     |
| Regras automáticas de piloto virarem padrão      | Preservar limites/métodos atuais; qualquer ampliação exige decisão separada          |
| Dataset QA pequeno mascarar escala               | Teste de cardinalidade e backlog além dos 52, sem jobs pagos artificiais             |
| Troca de branch incompatível com SQL/capability  | Homologar SHAs efetivos e matriz de compatibilidade antes de cada fase               |

## 18. Decisões que exigem aprovação

| Decisão                             | Recomendação da proposta                                                                                   | Limite até aprovação                                                              |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| A1 — fonte operacional única        | Ledger de obrigações e contrato determinístico, com outbox e autoridade global por epoch                   | V1 permanece único controlador                                                    |
| A2 — escopo anterior ao produto     | Pesquisa tipada por MM/MMV e aplicação por MMV_MY/produto; estender adapters versionados quando necessário | Não enviar scope não suportado ao Worker atual                                    |
| A3 — tentativas/infraestrutura      | Contadores separados e composição explícita de limites                                                     | Preservar maxAttempts=1 e controles atuais; não ampliar retries                   |
| A4 — SLA e definição de cobertura   | Aprovar SLO medido e conjunto de campos Spec/NOT_APPLICABLE por versão                                     | Não declarar 100% com denominador desconhecido                                    |
| A5 — migração/cutover               | Aprovar plano global DRAINING → V2, compatibilidade de APIs e rollback com dados novos                     | Nenhum segundo Planner, migration ou deploy autorizado por este documento         |
| A6 — saneamento de dados históricos | Tratar duplicidades de identidade/associações como migração de dados separada                              | Não fundir MMVs, apagar decisões ou corrigir catálogo nesta fase                  |
| A7 — automação de aplicação         | Manter exatamente as automações/validações já autorizadas                                                  | Ampliar aplicação automática, budgets, marcas ou fontes exige autorização própria |

Aprovar a arquitetura não equivale a aprovar novos limites financeiros, novas marcas, scraping de FIPE, publicação automática ou implementação imediata. Esta entrega encerra apenas a Fase 1 documental.

## Apêndice A — produtores de jobs identificados

Busca textual nas definições atuais: **38 funções com INSERT em agent_jobs**. A coluna de alcance se refere apenas aos quatro roots SQL citados no método. Funções não alcançadas podem ser consumidas por Worker, Web, trigger ou compatibilidade; não são declaradas mortas.

| Função                                                      | Alcançada no grafo dos quatro roots |
| ----------------------------------------------------------- | ----------------------------------- |
| `enqueue_brand_connector_job`                               | Não demonstrado nesses quatro roots |
| `enqueue_mmv_discovery_job`                                 | Não demonstrado nesses quatro roots |
| `enqueue_price_agent_ai_job`                                | Não demonstrado nesses quatro roots |
| `enqueue_price_agent_job`                                   | Não demonstrado nesses quatro roots |
| `enqueue_price_intelligence_job`                            | Não demonstrado nesses quatro roots |
| `enqueue_source_monitor_job`                                | Sim                                 |
| `qa_actionable_prev_source_plan`                            | Não demonstrado nesses quatro roots |
| `qa_canonical_cached_gaps`                                  | Sim                                 |
| `qa_dispatch_fipe_my`                                       | Sim                                 |
| `qa_enqueue_due_mmv_launch_checks`                          | Não demonstrado nesses quatro roots |
| `qa_legacy_mmv_execute`                                     | Sim                                 |
| `qa_my_prev_other_admission`                                | Não demonstrado nesses quatro roots |
| `qa_my_prev_price_admission`                                | Não demonstrado nesses quatro roots |
| `qa_request_fipe_investigation`                             | Não demonstrado nesses quatro roots |
| `qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan` | Sim                                 |
| `qa_runtime_normal_qa_price_prev_qa_s28_paid_plan`          | Sim                                 |
| `qa_runtime_normal_qa_s28_paid_plan`                        | Sim                                 |
| `qa_runtime_normal_qa_s28g_reconcile`                       | Sim                                 |
| `qa_runtime_normal_qa_s28j_expand`                          | Sim                                 |
| `qa_runtime_normal_qa_s28k_dependencies`                    | Sim                                 |
| `qa_runtime_prev_claim_next_agent_job`                      | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_commercial_previous_qa_s28_paid_plan`   | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_price_prev_qa_s28_paid_plan`            | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_s28_paid_plan`                          | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_s28b_materialize_work`                  | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_s28g_reconcile`                         | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_s28j_expand`                            | Não demonstrado nesses quatro roots |
| `qa_runtime_prev_qa_s28k_dependencies`                      | Não demonstrado nesses quatro roots |
| `qa_runtime_spec_plan`                                      | Sim                                 |
| `qa_s28_advance_price_batch`                                | Não demonstrado nesses quatro roots |
| `qa_s28b_materialize_work`                                  | Sim                                 |
| `qa_s28e_ford_price`                                        | Não demonstrado nesses quatro roots |
| `qa_s28e_verified_specs`                                    | Não demonstrado nesses quatro roots |
| `qa_s28f_plan`                                              | Não demonstrado nesses quatro roots |
| `qa_s28h_apply`                                             | Sim                                 |
| `qa_watcher_flight_plan`                                    | Sim                                 |
| `s27e_enqueue_approved_alias_finding`                       | Não demonstrado nesses quatro roots |
| `s27f_enqueue_source_validity_approved`                     | Não demonstrado nesses quatro roots |

Há ainda a fila Watcher RSS e atualizações de estado/recuperação de jobs. O corte deve cobrir ambas e os callbacks do Worker, não apenas os INSERT desta tabela.

## Apêndice B — triggers diretamente relacionados

Os 58 triggers abaixo foram encontrados no catálogo de QA. Incluem sinais, aplicação especializada e proteções; não se propõe removê-los em bloco.

| Tabela                          | Trigger → função                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `agent_decision_events`         | `qa_review_decision_guard` → `qa_review_archive_guard`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `agent_evidence`                | `qa_canonical_evidence_ready` → `qa_canonical_run_dirty`<br>`qa_legacy_mmv_dirty_evidence` → `qa_legacy_mmv_dirty`<br>`qa_review_evidence_guard` → `qa_review_archive_guard`                                                                                                                                                                                                                                                                                                                                                                            |
| `agent_findings`                | `qa_legacy_mmv_dirty_finding` → `qa_legacy_mmv_dirty`<br>`qa_review_capture_context` → `qa_review_capture_context`<br>`qa_review_finding_frozen` → `qa_review_archive_guard`<br>`s27e_approved_alias_enqueue` → `s27e_enqueue_approved_alias_finding`                                                                                                                                                                                                                                                                                                   |
| `agent_fipe_mapping_candidates` | `qa_review_fipe_frozen` → `qa_review_archive_guard`<br>`s27_prepare_fipe_candidate_dependency_insert` → `s27_prepare_fipe_candidate_dependency`                                                                                                                                                                                                                                                                                                                                                                                                         |
| `agent_jobs`                    | `qa_runtime_guard_job_scope` → `qa_runtime_guard_job_scope`<br>`qa_s28_guard_agent_job` → `qa_s28_guard_agent_job`                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `agent_mmv_identity_reviews`    | `qa_legacy_mmv_dirty_identity_review` → `qa_legacy_mmv_dirty`<br>`qa_legacy_mmv_identity_review_guard` → `qa_legacy_mmv_review_guard`<br>`qa_review_identity_guard` → `qa_review_archive_guard`                                                                                                                                                                                                                                                                                                                                                         |
| `agent_review_cases`            | `qa_review_case_frozen` → `qa_review_archive_guard`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `agent_reviews`                 | `brand_connector_review_lock` → `lock_brand_connector_review`<br>`qa_legacy_mmv_dirty_review` → `qa_legacy_mmv_dirty`<br>`qa_legacy_mmv_review_guard` → `qa_legacy_mmv_review_guard`<br>`qa_review_history_guard` → `qa_review_archive_guard`<br>`qa_sync_fipe_reviews_after_review` → `qa_sync_fipe_reviews`                                                                                                                                                                                                                                           |
| `agent_runs`                    | `qa_canonical_run_completed` → `qa_canonical_run_dirty`<br>`qa_s28_guard_generation_run` → `qa_s28_guard_generation_run`<br>`s26_product_year_dependency_intake` → `s26_enqueue_model_year_handoffs`                                                                                                                                                                                                                                                                                                                                                    |
| `agent_source_change_events`    | `source_semantic_audit` → `qa_s28g_event_audit`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `agent_source_snapshots`        | `qa_autonomy_input_changed` → `qa_autonomy_input_changed`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `agent_spec_source_validities`  | `s27f_enqueue_source_validity_approved` → `s27f_enqueue_source_validity_approved`                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `catalog_mmv_fipe_mappings`     | `agent_fipe_confirmed_mapping_stage_my` → `agent_fipe_on_confirmed_mapping`<br>`qa_legacy_mmv_dirty_fipe` → `qa_legacy_mmv_dirty`                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `catalog_mmv_model_years`       | `qa_legacy_mmv_dirty_my` → `qa_legacy_mmv_dirty`<br>`qa_mmv_my_history` → `qa_mmv_my_history_guard`                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `catalog_mmvs`                  | `qa_canonical_mmv_parent` → `qa_canonical_mmv_parent_guard`<br>`qa_legacy_mmv_dirty_canonical` → `qa_legacy_mmv_dirty`<br>`s26_canonical_mmv_handoff_resolution` → `s26_complete_matching_mmv_handoffs`                                                                                                                                                                                                                                                                                                                                                 |
| `catalog_models`                | `qa_autonomy_input_changed` → `qa_autonomy_input_changed`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `product_public_prices`         | `product_public_prices_prevent_terminal_delete` → `prevent_published_pricing_delete`<br>`product_public_prices_prevent_terminal_identity_change` → `guard_product_public_price_identity_for_correction`<br>`product_public_prices_prevent_terminal_v2_change` → `guard_product_public_price_v2_for_correction`<br>`product_public_prices_require_publication_function` → `prevent_direct_pricing_publication`<br>`product_public_prices_set_pricing_updated_at` → `set_pricing_updated_at`<br>`qa_autonomy_input_changed` → `qa_autonomy_input_changed` |
| `product_specs`                 | `qa_autonomy_input_changed` → `qa_autonomy_input_changed`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `products`                      | `qa_canonical_product_identity` → `qa_canonical_product_guard`<br>`qa_legacy_mmv_dirty_product` → `qa_legacy_mmv_dirty`<br>`qa_products_my_only` → `qa_products_my_only_guard`                                                                                                                                                                                                                                                                                                                                                                          |
| `qa_execution_policy_revisions` | `s28e_sync` → `qa_s28e_sync`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `watcher_ai_revision_jobs`      | `qa_watcher_completed_analysis_handoff` → `qa_watcher_analysis_handoff`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `watcher_article_revisions`     | `watcher_revisions_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `watcher_batch_items`           | `watcher_batch_items_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `watcher_batches`               | `watcher_batches_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `watcher_candidate_evidence`    | `qa_canonical_watcher_evidence_confirmed` → `qa_canonical_watcher_evidence`<br>`watcher_evidence_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `watcher_candidates`            | `qa_canonical_watcher_confirmed` → `qa_canonical_watcher_model`<br>`qa_canonical_watcher_rejection` → `qa_canonical_watcher_rejection_guard`                                                                                                                                                                                                                                                                                                                                                                                                            |
| `watcher_hints`                 | `watcher_hints_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `watcher_intelligence_receipts` | `watcher_intelligence_receipts_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `watcher_intelligence_reviews`  | `watcher_intelligence_reviews_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `watcher_intelligence_units`    | `watcher_intelligence_units_immutable` → `watcher_immutable`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |

Os 49 triggers públicos restantes são de domínios adjacentes. Importações devem convergir pelos fatos de catálogo/preço/Spec e comandos autorizados; seus validadores próprios permanecem preservados.

## Apêndice C — assinaturas de evidência da auditoria

Hashes MD5 de definição PostgreSQL servem para identificação/drift de DDL nesta auditoria, não para prova de integridade de fonte. Snapshots e evidência mantêm SHA-256 e seus validadores.

| Função                                 | Hash da definição observada        |
| -------------------------------------- | ---------------------------------- |
| `claim_next_agent_job`                 | `d8433699dfcf8072467e1fbbf5709536` |
| `qa_s28_flight_poll`                   | `c3b8fce416ed991ec3a18d22912982b5` |
| `qa_autonomy_reconcile_one`            | `bd5796766c4e0102adce59fbb883910e` |
| `qa_autonomy_input_changed`            | `5c251980c992385392f62f12c3995caa` |
| `qa_legacy_mmv_dirty`                  | `99370e8dd9b8dc8b24fb45c2a8f67db9` |
| `qa_s28e_checkpoint`                   | `18dfab423a22fa40eb1557b36ab36d58` |
| `qa_s28l_replan_revision`              | `7f3570acde5fb21d6dd1aa35aa7e6ca0` |
| `qa_legacy_mmv_dependencies`           | `ab24b0baa09363b5f86c5b72a231481a` |
| `qa_price_prev_qa_s28b_stage_proposal` | `10b75861a0e1c85a33c3a5f7564ee951` |
| `qa_s28b_materialize_work`             | `15d750aa535275a36060a9e9ccaa7334` |
| `qa_price_chain_candidate`             | `298c91bb46f3fcb052a9df18b499152f` |
| `qa_price_chain_preflight`             | `61c25e59874f8e33bdecf8a7b793912b` |
| `qa_runtime_spec_plan`                 | `f568bfaa090330a90011606e3a739706` |
| `qa_runtime_job_contract`              | `03e48e63cce18d05921437d0fe67dc6b` |
| `qa_runtime_claim_ready`               | `c401b82a03dc5892716d233bec4b4382` |
| `qa_runtime_source_retry_allowed`      | `82a85931e1c350981d519ede4f1ac4b4` |
| `qa_s28_flight_reserve`                | `c7678665b56f9b376a77a29a97695110` |
| `qa_s28_gate_openai_send`              | `8080e5ca5b18aeb5233f1439c648cf33` |
| `qa_s28_flight_finish`                 | `2ab33b5b4dca0ed9bfcf03f85e34b94e` |
| `qa_review_actionability`              | `a4c86026e18f1117ac1268ad47da5130` |
| `qa_review_readiness_tick`             | `1d9fdf8985db890ed285d9927ae43824` |
| `qa_price_review_contract`             | `ee83e61d2eaf82eaf5100dd09295693e` |
| `qa_watcher_schedule_contract`         | `8b20dbcc3f9552812e6c37d43424cfba` |
| `qa_watcher_schedule_tick`             | `cc82012cf5d236efb0a02bf19d40fc83` |
| `qa_canonical_identity_apply`          | `b7c52a17d88de3ccbafeb45d7019e887` |
| `qa_register_incremental_identity`     | `de3f5618b7ec775c14f0648e7438bc8f` |
| `s26_enqueue_model_year_handoffs`      | `2648a0318992dc3c76d5b622af5d61cf` |

Leituras usadas: pg_proc/pg_get_functiondef, pg_trigger/pg_get_triggerdef, information_schema e SELECT agregado das tabelas citadas. Nenhum RPC operacional de tick, claim, dispatch, reserve, decision ou publicação foi invocado nesta Fase 1.

## Apêndice D — referências locais e revisão

- [Aceite final e recibos reais](../agents/SPRINT_28_FINAL_ACCEPTANCE_QA.md).
- [Auditoria de autonomia/cobertura](../agents/AUTONOMY_COVERAGE_QA.md).
- [Runtime gates e inventário histórico](../agents/RUNTIME_GATES_CONSOLIDATION.md).
- [ADR de recuperação e performance](decisions/ADR-028L-PLANNER-RECOVERY.md).
- [Worker existente](../../scripts/agents/agent-job-worker.ts).
- [Adaptador Worker/Flight](../../packages/adapter-supabase/src/qa-worker.ts).
- [Classificação de falhas/retry](../../packages/core/src/agents/runtime-job-policy.ts).
- [Contrato comercial atual](../../supabase/migrations/20261229174637_qa_commercial_price_review_contract.sql); os hashes atuais do apêndice prevalecem sobre nomes históricos.

Validação desta fase: revisão de consistência do documento, links locais sem referências ausentes, Prettier e git diff --check aprovados. Uma segunda leitura das 536 assinaturas/hashes de funções públicas não encontrou funções adicionadas, removidas ou alteradas durante o inventário. Isso não implica congelamento dos dados: a operação autônoma existente continuou. O escopo Git final contém somente este documento e notas em AI_CONTEXT.md/CHANGELOG.md. Lint, typecheck, test, build e ensaios de migration/rollback V2 não se aplicam a uma proposta sem implementação e não foram executados nesta fase.
