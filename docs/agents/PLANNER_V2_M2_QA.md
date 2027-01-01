# Planner V2 — M2: eventos duráveis e compatibilidade QA

Atualização posterior: M2 aprovada e M3 autorizada; a materialização shadow e o ensaio isolado estão em [PLANNER_V2_M3_QA.md](PLANNER_V2_M3_QA.md). Este relatório conserva o estado e as restrições do marco M2. M4/cutover real continuam fora do escopo.

M1 aprovada; M2 implementada e quatro migrations aplicadas **somente em QA** (`shfsjyjxmgwnlexmdkcs`). V1 permanece a única autoridade operacional. A V2 persiste eventos e recibos de avaliação shadow; não materializa obrigações operacionais, jobs, findings, sends ou reservas. Não houve deploy Web/Worker, alteração de UX, política 701, Production ou Legacy. M3/cutover continuam PENDENTES de aprovação.

Referências: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md) e [M1](PLANNER_V2_M1_QA.md).

## Contrato e atomicidade

[FactChange](../../packages/core/src/agents/planner-v2-events.ts), versão FACT_CHANGE_V1, contém entidade, revisão monotônica por entidade, versão anterior/nova dos fatos, dimensões alteradas, chave da fonte, escopo anterior/atual, transação, correlação, ator e origem. BRAND, MM, MMV, MMV_MY, PRODUCT e SOURCE_OPPORTUNITY estão cobertos; uma oportunidade técnica desconhecida usa escopo conservador de reavaliação, sem criar identidade comercial.

Os observers AFTER INSERT/UPDATE/DELETE executam na mesma transação autorizada da mutação. Falha na captura aborta a mutação; rollback remove evento, estado semântico e revisão. O clock por entidade serializa concorrentes. Source-state separa digest semântico de revisão agregada, evitando eventos por timestamps, checkpoints, heartbeat, HTTP 304 e snapshots repetidos com IDs de transporte novos. O baseline de snapshots existentes não inventa eventos históricos.

A leitura entrega somente a próxima revisão não reconhecida de cada entidade. Não usa cursor global de ID/horário, que poderia perder uma transação com commit tardio. ACK exige prefixo ordenado, digest canônico SHA-256, contrato SHADOW/V1/executionAuthorized=false e unicidade por consumidor/evento e consumidor/entidade/revisão. Concorrentes geram um único recibo; replay retorna ALREADY_CONSUMED. Falha de consumidor deixa o evento pendente. Não há limpeza automática da outbox nem captura dos próprios ACKs.

O [adapter](../../packages/adapter-supabase/src/planner-v2-events-adapter.ts) lê eventos antes dos fatos, monta fotografia MVCC única e reavalia conservadoramente a marca inteira; escopo técnico desconhecido reavalia o universo autorizado. Relinks/deletes preservam ambos os escopos. Não se afirma fanout fino por produto nesta fase. O [CLI](../../scripts/agents/planner-v2-m2-shadow-cli.ts) é offline: prepara ACKs sem conexão; os ACKs reais desta validação foram enviados exclusivamente ao RPC de metadados via conector QA.

## Matriz de captura

Há **88 fontes físicas public com observer habilitado + 1 fonte privada de revisão do adapter**. O [inventário completo](receipts/planner-v2-m2-verification-qa.json) identifica tabela, dimensão, modo e trigger de cada fonte.

| Caminho autorizado            | Fontes/contratos observados                                                                                               | Resultado                                                          |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| Watcher → oportunidade        | schedule jobs, sources/source-state, feeds, artigos/revisões, hints, candidatos, evidências, unidades/recibos/revisões IA | WATCHER, OPPORTUNITY, EVIDENCE, DECISION; saúde sem ruído de lease |
| Brand/MM/MMV                  | identidades/aliases/conectores, catalog_models, catalog_mmvs, aliases canônicos e links do operador                       | BRAND/MM/MMV/IDENTITY                                              |
| FIPE                          | mappings, candidatos, MYs e valuation history, exclusões existentes                                                       | FIPE/MY; valor FIPE nunca prova MSRP                               |
| MY/produto                    | catalog_mmv_model_years, products, eventos canônicos                                                                      | MY/PRODUCT; antigo e novo escopo preservados                       |
| Price                         | preços publicados, observações, cache de identidade, provas comerciais, aplicabilidade MY                                 | PRICE/EVIDENCE/DECISION                                            |
| Spec                          | valores/cobertura/documentos/observações, seleção, aliases/carryover/validade e decisões                                  | SPEC/EVIDENCE/DECISION                                             |
| Dicionário Spec               | specs, aliases/regras, constraints, escalas/opções e conversões de unidades                                               | SPEC_DICTIONARY; reavaliação conservadora                          |
| Revisões e intervenção manual | findings/evidence, reviews/cases/readiness, decisões/handoffs, links e bindings manuais                                   | FINDING/REVIEW/ACTIONABILITY/DECISION                              |
| Tentativa/recuperação         | jobs, runs, runtime state, dependências e eventos                                                                         | ATTEMPT/OUTCOME/RETRY/DEPENDENCY                                   |
| Agenda/capability/financeiro  | policy revisions, windows, Worker capabilities, budget/cost policy, reservas e permits existentes                         | SCHEDULE/CAPABILITY/POLICY/FINANCIAL_EXPOSURE; somente observação  |
| Versão do adapter             | bootsy_planner_v2.compatibility_revisions                                                                                 | ACTIVATE/UPDATE; evento técnico real por marca                     |

Captura é das mutações persistidas nessas fontes; não transforma cada SELECT, poll ou simples passagem do tempo em evento. Expiração/agenda é calculada pela fotografia atual; entrega temporal/autonomia operacional pertence às próximas fases. Novas tabelas/caminhos futuros exigem atualização explícita do inventário.

## Compatibilidade e as 420 decisões

O [adapter M2](../../packages/adapter-supabase/src/planner-v2-m2-compatibility.ts) lê agenda efetiva/Flight Control, allowlists/fontes, capabilities reais do Worker, outcomes/retries/cooldown e validadores de revisão existentes. Não calcula saldo financeiro alternativo. Pesquisa Price/Spec continua independente de FIPE/MY; aplicação exige prova de escopo/ano e ação válida.

A ponte de pesquisa MMV → executor PRODUCT só é aceita quando existe um único produto canônico inequivocamente aplicável, com MY canônico; nunca escolhe arbitrariamente um MY nem cria produto fictício. Pesquisa pré-produto continua elegível conceitualmente, mas capabilities ausentes são bloqueios reais.

| Marca      | WAITING_CAPABILITY M1 | Limitação do adapter resolvida | Escopo ausente no executor | Contrato legado não certificado |
| ---------- | --------------------: | -----------------------------: | -------------------------: | ------------------------------: |
| BAIC       |                    25 |                             17 |                          8 |                               0 |
| GWM        |                   103 |                             49 |                         54 |                               0 |
| Jeep       |                   142 |                             76 |                         63 |                               3 |
| Kia        |                    16 |                             14 |                          2 |                               0 |
| Volkswagen |                   134 |                             90 |                         40 |                               4 |
| **Total**  |               **420** |                        **246** |                    **167** |                           **7** |

Restam **174 WAITING_CAPABILITY**, e não 420 capacidades faltantes. Os sete casos preservam bloqueio por correspondência de evidência paga/lease atual não certificada. Não reinterpretar política nova ou mudança de catálogo como evidência nova para repetir gasto.

Universo: **52 produtos ativos, 16 MM, 49 MMV, 17 MMV_MY, cinco marcas e oito oportunidades Watcher**, 147 entidades, 707 projeções e 541 obrigações propostas em memória. [Matriz por decisão e recibos preparados](receipts/planner-v2-m2-natural-shadow-qa.json). READY é elegibilidade lógica, não admissão financeira.

| Estado V2          | Antes do job natural | Após job natural, fatos atuais |
| ------------------ | -------------------: | -----------------------------: |
| READY              |                  197 |                            141 |
| RETRY_WAIT         |                    0 |                             56 |
| SATISFIED          |                  201 |                            201 |
| WAITING_CAPABILITY |                  174 |                            174 |
| WAITING_EVIDENCE   |                   48 |                             48 |
| WAITING_DEPENDENCY |                   86 |                             86 |
| WAITING_HUMAN      |                    1 |                              1 |

As 56 mudanças para RETRY_WAIT refletem o outcome/recuperação observável; não são enriquecimentos. Spec parcial/denominador desconhecido não foi promovida a cobertura completa.

## Evidências, revisões e desempenho

Os 536 contratos/funções public existentes foram comparados por definição: **zero alterações**. Autorização, integridade, evidência comercial, MY, vigência e publicação continuam nos validadores atuais.

A primeira leitura integral validou 55 contratos e demorou **118.255,289 ms**. Foi substituída por shortlist + validação fresca limitada a **quatro referências por chamada**: medição QA **405,577 ms**, sob statement_timeout de oito segundos. A shortlist não prova aprovação. Eventos com referências além do lote são adiados sem ACK; reavaliação lê novamente fatos atuais.

Na fotografia final, duas revisões candidatas foram revalidadas; uma MMV está vinculada ao produto 1123, a outra não tem vínculo canônico suficiente para projeção por produto. **PENDENTE:** binding de leitura do caso não associado. Não criar produto para contornar isso. As outras 54 referências do registro (inclusive cinco decididas e 49 em investigação) ficam para validação sob demanda; ausência no lote não significa evidência inválida. Nenhuma revisão foi aprovada/rejeitada, escondida ou alterada.

A limitação por lote reduz trabalho, mas não promete duração constante de todos os verificadores de domínio. Timeout deixa o evento pendente. Futura integração deve preservar esse contrato de deferimento.

## Recibos reais de QA

1. Ativação/duas atualizações reais do contrato de leitura produziram **15 eventos técnicos**, três revisões por cada uma das cinco marcas; todos consumidos no shadow.
2. Sem disparo nosso, a V1 executou o job GWM Spec **f35bcd0f-fab9-4d8b-835a-e5b78ec4ef67**, produto 1173, criado **31/12/2026 14:29:20 UTC**, concluído 14:29:28 UTC. Produziu **11 eventos** em agent_jobs, agent_runs e qa_runtime_job_state.
3. [Eventos naturais persistidos](receipts/planner-v2-m2-natural-events-qa.json) → [fotografia posterior única](receipts/planner-v2-m2-natural-compatible-qa.json) → [decisões e ACKs preparados](receipts/planner-v2-m2-natural-shadow-qa.json) → [11 ACKs reais CONSUMED](receipts/planner-v2-m2-natural-acks-qa.json).
4. Outcome real: SOURCE_OUTCOME_RECORDED, um alvo, zero findings, zero providerCalls, USD 0, sem publicação. COMPLETED não comprova enriquecimento.
5. [Fechamento real](receipts/planner-v2-m2-closure-qa.json), **14:48:03 UTC**: outbox 26, recibos primários 26, pending vazio. Consumidor de replay concorrente separado mantém um recibo histórico; não é segundo Planner operacional.
6. [Replay concorrente real](receipts/planner-v2-m2-concurrent-replay-qa.json): mesmo evento, duas chamadas, CONSUMED + ALREADY_CONSUMED, exatamente um recibo.
7. [Regressão real QA com rollback](receipts/planner-v2-m2-qa-rollback.json): cinco marcas, alteração transacional, snapshots repetidos/304 e recuperação do observer; **154,939 ms**, nenhum dado de catálogo/fonte persistido pela sonda.

| Proteção                          | Antes                            | Fechamento                       |
| --------------------------------- | -------------------------------- | -------------------------------- |
| Política (hash integral)          | f26160bda3d7b48fdaa3f23a174b2f32 | igual                            |
| Catálogo (hash integral products) | a11c3ff9c1fa3e7d352eced512c03123 | igual                            |
| Histórico financeiro              | 07eb3c323de5b8023a7c610703b945ee | igual                            |
| Reservas / UNKNOWN                | 86 / 16                          | 86 / 16                          |
| Jobs globais                      | 1221                             | 1222: um job natural V1, zero V2 |

701 mantém SUPERVISED, BAIC/GWM/Jeep/Kia/Volkswagen ON, Ford OFF, Watcher ON/autoRun OFF/4x, Generation Classifier OFF, limites USD 0,10/dia e USD 10/mês e concorrência global 1.

## Migrations, isolamento e rollback

Aplicadas em QA e alinhadas aos arquivos locais:

- [20261231134715 — outbox](../../supabase/migrations/20261231134715_qa_planner_v2_m2_outbox.sql).
- [20261231134720 — leitura compatível](../../supabase/migrations/20261231134720_qa_planner_v2_m2_read_compatibility.sql).
- [20261231135959 — baseline semântico](../../supabase/migrations/20261231135959_qa_planner_v2_m2_semantic_baseline.sql).
- [20261231142054 — leitura limitada](../../supabase/migrations/20261231142054_qa_planner_v2_m2_bounded_read_context.sql).

Metadata privada com RLS sem políticas, sem grants diretos nem para service_role. Apenas RPCs explicitamente autorizadas; anon/authenticated não podem forjar eventos/ACKs. A sonda real confirmou leitura por RPC service_role e acesso direto negado. Advisor: zero WARN/ERROR novos no escopo; INFO rls_enabled_no_policy é deliberado deny-by-default, não justificativa para ampliar grants.

Rollback: executar [script transacional](../../scripts/agents/test/planner-v2-m2-rollback.sql), desabilitando observers do registro e revogando ACK de serviço; manter schema/eventos/recibos para diagnóstico. V1 já é autoridade, portanto não há troca de dispatcher. A própria trilha de versão do adapter permanece auditável. O mecanismo foi ensaiado em banco descartável e em subtransação QA revertida; **rollback persistente não foi aplicado**. Reativação exige verificar fontes, conceder ACK novamente e repetir replay no mesmo consumidor; não apagar/recriar clocks.

Referências técnicas: [triggers Supabase](https://supabase.com/docs/guides/database/postgres/triggers), [RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) e [locking PostgreSQL](https://www.postgresql.org/docs/current/explicit-locking.html).

## Testes e limites de aceite

[Recibo de validação e hashes dos logs](receipts/planner-v2-m2-validation.json). Logs integrais locais em tmp/planner-v2-m2; o recibo preserva os resultados sem afirmar sucesso das verificações globais com falhas.

- **53 testes TypeScript** relevantes: 24 core M1, 14 adapter M1, 15 M2.
- **21 testes Postgres 17**: concorrência por entidade/cinco marcas, rollback, commit tardio, ruído, captura fail-closed, falha de consumidor, replay, ACK ordenado/adulterado, dedupe, permissões, reparent/delete e rollback operacional. [Recibo](receipts/planner-v2-m2-postgres-tests.json).
- Fixture descartável contém estrutura e não reproduz todos os guards de negócio. A regressão real QA cobre separadamente constraints/observers atuais; tentativas iniciais da sonda foram recusadas corretamente por colunas geradas/unicidade e corrigidas sem alterar esses guards.
- pnpm typecheck e pnpm build passaram. ESLint dos arquivos M2 passou.
- Verificações globais executadas: pnpm lint falha com sete erros preexistentes; pnpm test com nove testes preexistentes (1723 passam no core); pnpm format:check aponta 401 arquivos preexistentes. Baseline limpo da M1 reproduz as falhas documentadas. Não foram corrigidos arquivos alheios.
- Ambiente local Node 24.18.0; projeto declara Node 22.x. Risco residual de versão registrado.
- Sem deploy de aplicação. Foram conferidas versões efetivas diferentes de Web (07ac5427) e Worker (2b3416fc); nenhum contrato executável existente foi sobrescrito.

**Parecer:** captura durável, compatibilidade de leitura e prova shadow real da M2 entregues. As 174 limitações justificadas, binding de revisão sem entidade, pesquisa pré-produto sem executor e certificação dos sete escopos legados continuam explícitos. Não há garantia de convergência operacional/ledger de obrigações nesta fase. Nenhuma autorização para M3, cutover ou execução financeira V2 foi inferida.
