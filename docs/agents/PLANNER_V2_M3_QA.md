# Planner V2 — M3: backfill e ensaio de corte em QA

M2 aprovada. M3 implementada **somente em QA** (`shfsjyjxmgwnlexmdkcs`): ledger durável SHADOW, backfill por cursor, correlação histórica e reconciliação de eventos. V1 permanece a única autoridade operacional. **Zero execução, job, send, reserva, finding ou publicação V2. M4 não executada.** Política 701, Production e Legacy preservados; sem deploy Web/Worker ou UX.

Referências obrigatórias: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [M1](PLANNER_V2_M1_QA.md) e [M2](PLANNER_V2_M2_QA.md).

## Resultado e matriz antes/depois

A fotografia cobre os mesmos **147 entes: 52 produtos ativos, 16 MM, 49 MMV, 17 MMV_MY, cinco marcas e oito oportunidades Watcher**. Inclui produtos privados e identidades anteriores a produto. Não cria produtos fictícios nem MMVs separados por MY.

| Medida                                                    |                                M2 / entrada M3 |                   Fechamento M3 |
| --------------------------------------------------------- | ---------------------------------------------: | ------------------------------: |
| Obrigações canônicas propostas                            |                 541 em memória; zero no ledger |             **541 persistidas** |
| Projeções canônicas                                       |                                 707 em memória |             **707 persistidas** |
| Recuperação de histórico/associação/finanças              |                     Sem obrigações V2 duráveis |    **45 obrigações adicionais** |
| Ledger total / projeções totais                           |                                          0 / 0 |                   **586 / 752** |
| Referências históricas correlacionadas/classificadas      |                            Leitura M2 limitada | **4.274 persistidas por frame** |
| Eventos reconciliados pelo consumidor M3                  |                                              0 |                         **644** |
| Eventos pendentes no fechamento                           | 639 na entrada; cinco chegaram durante a carga |                           **0** |
| Projeções / referências a obrigações inexistentes         |                              Não materializado |                       **0 / 0** |
| Obrigações abertas sem recuperação / objetivos duplicados |                              Não materializado |                       **0 / 0** |
| SATISFIED sem prova                                       |                              Não materializado |                           **0** |

“100%” refere-se às 707 projeções do universo canônico autorizado: todas têm obrigação proprietária, inclusive as satisfeitas com prova. Não significa 100% dos veículos enriquecidos nem adoção semântica integral de todo registro histórico.

| Marca/escopo                          | Canônicas | Recuperação adicional |   Total | Satisfeitas com prova | Abertas com recuperação |
| ------------------------------------- | --------: | --------------------: | ------: | --------------------: | ----------------------: |
| BAIC                                  |        31 |                     0 |      31 |                    12 |                      19 |
| GWM                                   |       126 |                    20 |     146 |                    26 |                     120 |
| Jeep                                  |       200 |                     5 |     205 |                    56 |                     149 |
| Kia                                   |        22 |                     4 |      26 |                    12 |                      14 |
| Volkswagen                            |       162 |                     0 |     162 |                    67 |                      95 |
| Exposição financeira histórica global |         0 |                    16 |      16 |                     0 |                      16 |
| **Total**                             |   **541** |                **45** | **586** |               **173** |                 **413** |

Estados dos proprietários: READY 114; WAITING_CAPABILITY 113; WAITING_DEPENDENCY 108; WAITING_EVIDENCE 24; RETRY_WAIT 30; WAITING_HUMAN 1; WAITING_POLICY 7; RECONCILIATION_REQUIRED 16; SATISFIED 173. As 174 esperas de capability da M2 são **projeções**, compartilhadas entre 113 proprietários; não foram removidas ou habilitadas.

[Recibo operacional e invariantes SQL](receipts/planner-v2-m3-operational-qa.json), [ledger efetivamente persistido com IDs e provas](receipts/planner-v2-m3-ledger-qa.json).

[Fechamento adicional às 16:37:56 UTC](receipts/planner-v2-m3-closure-qa.json): 586 obrigações, 644 recibos, nenhum evento pendente e os mesmos hashes de política, catálogo e finanças.

## Contratos e persistência

- [Contratos](../../packages/contracts/src/planner-v2.ts): itens/metadados de frame e decisão de compatibilidade versionados.
- [Preparação determinística](../../packages/adapter-supabase/src/planner-v2-m3-ledger.ts): reutiliza o core M1/M2, sem substituir seus predicados de cobertura.
- [Leitura MVCC](../../packages/adapter-supabase/src/planner-v2-m3-reader.ts): fatos atuais, contratos M2, frontier por entidade e histórico na mesma fotografia.
- [Adapter opt-in](../../packages/adapter-supabase/src/planner-v2-m3-adapter.ts): somente RPCs de metadados; não importado por polling, Web, Worker ou dispatcher.
- [CLI offline](../../scripts/agents/planner-v2-m3-shadow-cli.ts): lê UTF-8 explicitamente e prepara frame, sem conexão operacional.

Tabelas privadas separam controle SHADOW/V1, frames imutáveis, staging, obrigações, projeções, avaliações, referências históricas, recibos de eventos e isenções por saída do universo. goal_key é único, obligation_id é estável e projeções apontam para o proprietário canônico. A decisão pura conserva persisted=false; a materialização é uma responsabilidade separada, explicitamente shadow.

SATISFIED continua exigindo COVERAGE_V1, versão atual dos fatos e referências canônicas de prova. COMPLETED, checkpoint, owner textual, outcome APPLIED isolado ou reserva conciliada não substituem prova. Spec com denominador desconhecido permanece parcial/unknown.

As obrigações de compatibilidade usam objetivos próprios: RECONCILE_FINANCIAL_EXPOSURE, ASSOCIATE_REVIEW, RECOVER_LEGACY_HANDOFF e ADOPT_EXISTING_EXECUTION. Não disfarçam exposição financeira como pesquisa de veículo.

## Backfill, concorrência e replay

1. Capturar fatos/histórico/frontier em um SELECT MVCC, antes de preparar o frame.
2. begin fixa ID, metadados, contagem e manifest SHA-256; repetir o ID com conteúdo diferente é recusado.
3. stage recebe no máximo 100 itens / 1,5 MB por chamada. Cada item tem digest canônico. seal exige contagem e digest completos, proprietário independente para cada projeção e referências sem órfãos.
4. step processa até 100 itens após cursor lexicográfico persistido. Escritas e avanço do cursor são atômicos. Falha/rollback mantém o cursor anterior; cursor futuro é recusado; repetição antiga retorna REPLAY.
5. Atualizações por obrigação/projeção somente vencem fotografias anteriores. Um backfill antigo que termina depois não sobrescreve avaliação mais recente. IDs e work_key permanecem estáveis; política/horário não autorizam reenvio pago.
6. consume só reconhece eventos após frame COMPLETE e até a revisão por entidade presente naquela fotografia. Não usa MAX global de ID/horário. Eventos novos ou commits tardios ficam para fotografia seguinte; não há confirmação antecipada.
7. Saída do universo gera isenção explícita OUTSIDE_CURRENT_FRAME_UNIVERSE_NOT_SATISFACTION, com frame/frontier de referência. Não apaga a obrigação nem a torna satisfeita. Reentrada reutiliza o ID.
8. Reuso entre frames é limitado a 100 pares chave/digest e passa pelo mesmo stage. Manifest final detecta qualquer reuso obsoleto.

A carga atual tem 5.026 itens por frame, aplicada em 51 passos de até 100 itens. O adapter permite limitar a quantidade de passos de cada invocação e retomar com o mesmo frame. A fotografia é uma leitura do universo QA atual; **não se afirma paginação de uma base histórica ilimitada**. Existe teto de 50 mil itens por frame: exceder exige evolução explícita de particionamento, não truncamento silencioso. Não existe serviço autônomo V2 nesta fase.

## Histórico e causas raiz remanescentes

| Classe                                               |          Quantidade | Tratamento M3 / recuperação                                                                                                                                    |
| ---------------------------------------------------- | ------------------: | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Escopos sem executor compatível                      |   **167 projeções** | Mantidos com EXECUTOR_SCOPE_UNSUPPORTED; implementar e certificar capability pré-produto/fan-out, sem produto fictício                                         |
| Contratos legados não certificados                   |     **7 projeções** | EVIDENCE_SCOPE_MAPPING_REQUIRED / LIVE_EXECUTION_READ_REQUIRED; não adotar envio/lease por inferência                                                          |
| Revisões sem associação suficiente no contrato atual |     **22 findings** | Obrigações ASSOCIATE_REVIEW; vincular identidade canônica comprovada, depois reavaliar. Não inventar opção humana executável                                   |
| Handoffs históricos desabilitados                    |               **7** | WAITING_POLICY; dispatch_enabled continua false. Não promover permit antigo                                                                                    |
| Reservas UNKNOWN                                     |              **16** | Obrigações financeiras específicas, mesmo quando cobertura canônica já está satisfeita. Recuperação por reconciliação autoritativa, nunca liberação automática |
| Execuções anteriores queued/running                  | **0 na fotografia** | Contrato/teste ADOPT_EXISTING_EXECUTION exige certificação de escopo/lease; não cria segunda tentativa                                                         |

| Marca      | Escopos ausentes | Contratos legados |
| ---------- | ---------------: | ----------------: |
| BAIC       |                8 |                 0 |
| GWM        |               54 |                 0 |
| Jeep       |               63 |                 3 |
| Kia        |                2 |                 0 |
| Volkswagen |               40 |                 4 |

As 22 pendências de associação foram conferidas no registro: todas FINDING; não são candidatos FIPE ou casos Spec com vínculo já disponível nessas tabelas. A obrigação exige associação verificável no contrato, sem declarar que qualquer produto de nome parecido seja o alvo. Não altera a fila ou as decisões existentes.

Histórico persistido: **1.111 jobs** do escopo/casos financeiros, 943 findings, 1.996 evidências, 56 referências de revisão, 34 decisões de finding, 41 eventos de decisão de caso, sete handoffs e **todas as 86 reservas**. Outcomes e retries são preservados junto ao job/run; evidência é ligada por finding/run/job exatos. A leitura não usa o limite M2 de 500 tentativas como se fosse todo o histórico.

**1.843 referências** têm correlação exata a obrigações; **2.431** permanecem UNMAPPED_HISTORICAL_REFERENCE, com fonte/ID e recuperação REQUIRE_CANONICAL_SCOPE_BEFORE_ADOPTION. Não são consideradas evidência de satisfação, tentativa por cada produto ou autorização para repetir gasto. Ausência de associação em histórico genérico não cria identidade. Pendências ativas de revisão, exposição e handoff têm suas próprias obrigações; registros terminais/genéricos permanecem rastreáveis. Adoção operacional integral desse legado continua PENDENTE.

## Execução real QA e integridade

Entrada: **31/12/2026 16:00:46 UTC**, 639 eventos, 1.237 jobs, 86 reservas/16 UNKNOWN. Política hash f26160bda3d7b48fdaa3f23a174b2f32.

O primeiro frame foi capturado às **16:13:21 UTC**. Às **16:17:31 UTC**, durante o backfill, o registro real da capability M3 instalada gerou **cinco eventos técnicos**, um por marca. São mudanças reais de contrato; **não são cinco avanços de veículos** e não foram fabricados jobs para a demonstração.

Uma transferência via PowerShell sem leitura UTF-8 explícita alterou caracteres de **16 itens históricos**. O manifest recusou o frame antes de qualquer obrigação ser aplicada. A carga recusada ficou em quarentena, com motivo e processed=0. Reuso por hash aproveitou 5.010 itens intactos; os 16 foram retransmitidos por Node UTF-8. **O mesmo manifest original passou**, sem alterar validador ou apagar dados.

- Frame recusado: 8bb4dbe4-2ea3-46cc-a928-5e929ea05c60.
- Frame inicial íntegro: **459b2c59-fd20-4f92-90c7-26db2e5f8595**, COMPLETE às 16:26:30 UTC.
- Consumo inicial: **639 reconhecidos, cinco posteriores mantidos pendentes**.
- Fotografia posterior: **16:26:53 UTC**, [entrada](receipts/planner-v2-m3-reconciled-qa.json) e [frame determinístico](receipts/planner-v2-m3-reconciled-frame.json).
- Frame reconciliado: **50b9ff6d-c5cf-4245-bf02-9de2d4067b84**, COMPLETE às **16:29:51 UTC**; 4.274 referências históricas reutilizadas somente por hash igual.
- Consumo posterior: **cinco eventos reconhecidos; pending=0**.
- Auditoria final às **16:30:40 UTC**: 586 IDs estáveis, zero duplicação/órfão/abertura sem recuperação; hash dos IDs 378142b82fa06effaec41f7036f4ed22.

Não ocorreu nova mutação de veículo pela V1 nessa janela de validação. A convivência com alteração canônica durante backfill foi ensaiada no Postgres isolado; em QA a prova de chegada concorrente usa os cinco eventos técnicos descritos, sem atribuir-lhes enriquecimento.

## Ensaio de cutover e rollback

[Ensaio Postgres](../../scripts/agents/planner-v2-m3-postgres-test.ts) em container descartável Postgres 17, sem rede; [recibo](receipts/planner-v2-m3-postgres-tests.json). O namespace de simulação rehearsal e suas funções **não foram instalados em QA**.

O protocolo ensaiado é global: V1/epoch1 → DRAINING/2 → V2/3 → DRAINING/4 → V1/5. Duas trocas concorrentes por CAS produzem uma vencedora; atores antigos são recusados pelo epoch; duas admissões simuladas da mesma work_key produzem um único recibo. Rollback preserva recibos e recusa repetição do trabalho. Zero agent_jobs e zero reservas no banco de ensaio.

**Limite:** é ensaio do protocolo/fencing em isolamento, não homologação dos entrypoints reais para M4. Todos os produtores atuais de claim/send ainda precisam aderir ao fence global, e os sete contratos legados precisam de certificação antes de qualquer corte real. Nenhuma autoridade QA foi alternada para V2.

Em QA, [replay concorrente e pausa com rollback](receipts/planner-v2-m3-replay-rollback-qa.json) retornaram REPLAY duas vezes, mantiveram o hash dos IDs e preservaram 86 reservas/16 UNKNOWN. O serviço recebeu M3_SHADOW_PAUSED durante a pausa. A transação foi revertida; o ledger permaneceu SHADOW/V1 e paused=false.

[Rollback de metadados](../../scripts/agents/test/planner-v2-m3-rollback.sql): pausar apenas a materialização shadow. Não remover tabelas, eventos ou obrigações; não restaurar snapshot de catálogo, repetir jobs ou liberar UNKNOWN. Retomar com o mesmo ID/cursor após corrigir a causa. Rollback persistente não foi aplicado.

## Migrations e segurança

Aplicadas apenas em QA:

- [20261231161317 — ledger shadow](../../supabase/migrations/20261231161317_qa_planner_v2_m3_shadow_ledger.sql).
- [20261231161940 — fronteira de leitura](../../supabase/migrations/20261231161940_qa_planner_v2_m3_snapshot_boundary.sql).
- [20261231162418 — recuperação íntegra de importação](../../supabase/migrations/20261231162418_qa_planner_v2_m3_import_recovery.sql).

Nove tabelas novas privadas têm RLS e deny-by-default. Service_role usa RPCs explícitos; não recebeu acesso direto ao schema. A leitura por RPC e negação de acesso direto foram validadas. **540 funções public preexistentes conservaram suas definições**, incluindo validadores, planejamento V1 e controles financeiros.

[Advisor QA](receipts/planner-v2-m3-security-qa.json): nenhum WARN/ERROR no escopo; INFO de [RLS sem políticas](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy) é deliberado nas tabelas privadas com grants diretos revogados. Não ampliar acesso para silenciar o INFO. Referência de [isolamento transacional PostgreSQL](https://www.postgresql.org/docs/current/transaction-iso.html).

| Proteção                          | Antes                            | Depois         |
| --------------------------------- | -------------------------------- | -------------- |
| Política 701 (hash integral)      | f26160bda3d7b48fdaa3f23a174b2f32 | igual          |
| Catálogo products (hash integral) | a11c3ff9c1fa3e7d352eced512c03123 | igual          |
| Histórico financeiro              | 07eb3c323de5b8023a7c610703b945ee | igual          |
| Jobs / reservas / UNKNOWN         | 1237 / 86 / 16                   | 1237 / 86 / 16 |

Mantidos SUPERVISED, cinco marcas ON, Ford OFF, Watcher ON/autoRun OFF/4x, Generation Classifier OFF, USD 0,10/dia, USD 10/mês e concorrência global um.

## Testes e parecer

- **67 testes TypeScript relevantes**: 24 core M1 + 14 adapter M1 + 15 M2 + 14 M3.
- **15 testes Postgres M3**: rollback, idempotência, concorrência, manifest, recusa de satisfação por checkpoint, recuperação de importação, cursor, escrita concorrente, frame obsoleto, pausa, permissões, eventos durante backfill, saída/reentrada de escopo e ensaio de fence.
- pnpm typecheck e pnpm build passaram. ESLint/Prettier restritos aos arquivos M3 passaram.
- pnpm lint global: sete erros preexistentes. pnpm test global: nove falhas da baseline mais um timeout de cinco segundos em commercial-document-domain-mapping; o arquivo adicional passou isoladamente com 18 testes. A suíte global não está verde.
- pnpm format:check global mantém problemas anteriores fora do escopo; resultado final e hashes dos logs no [recibo de validação](receipts/planner-v2-m3-validation.json).
- Node local 24.18.0; repositório declara 22.x. Divergência registrada, sem alterar a versão do projeto.

**Parecer M3:** ledger shadow, cobertura durável do universo atual e prova de reconciliação durante backfill entregues. Os bloqueios remanescentes estão explícitos com recuperação; nenhum foi convertido em autorização. Adoção integral de histórico genérico, homologação dos executores/fence real e operação autônoma V2 permanecem pendentes das fases aprovadas futuramente. **M4 não foi executada.**
