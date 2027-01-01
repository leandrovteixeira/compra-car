# Planner V2 — M4.1: compatibilidade e fencing QA

M4.1 implementada em QA, **sem cutover**. Autoridade operacional V1/epoch 1; ledger SHADOW/V1/execution_authorized=false. Política 701, SUPERVISED, cinco marcas, Ford OFF, Watcher ON/autoRun OFF/4x e Generation Classifier OFF preservados. Production, Legacy e UX não foram alterados.

Referências: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [M1](PLANNER_V2_M1_QA.md), [M2](PLANNER_V2_M2_QA.md), [M3](PLANNER_V2_M3_QA.md). O [plano M4.2](PLANNER_V2_M42_CUTOVER_PLAN.md) não foi executado.

## Resultado de compatibilidade

Universo preservado: 52 produtos ativos, 16 MM, 49 MMV, 17 MMV_MY, cinco marcas e oito oportunidades; 147 entidades, 707 projeções e 541 proprietários canônicos. READY significa elegibilidade lógica, **não** admissão financeira, execução ou cobertura satisfeita.

| Estado das 707 projeções | Antes M4.1 | Depois M4.1 |
| --- | ---: | ---: |
| READY | 141 | 308 |
| WAITING_CAPABILITY | 174 | 0 |
| WAITING_EVIDENCE | 48 | 55 |
| RETRY_WAIT | 56 | 56 |
| WAITING_DEPENDENCY | 86 | 86 |
| WAITING_HUMAN | 1 | 1 |
| SATISFIED com prova | 201 | 201 |

| Marca | Projeções sem escopo compatível recuperadas | Contratos terminais/no-replay |
| --- | ---: | ---: |
| BAIC | 8 | 0 |
| GWM | 54 | 0 |
| Jeep | 63 | 3 |
| Kia | 2 | 0 |
| Volkswagen | 40 | 4 |
| Total | 167 | 7 |

As 167 eram 16 pesquisas Price por MM, 16 Spec por MM, 32 Price por MMV, 32 Spec por MMV, 28 projeções de produto por pesquisa Price, 28 Spec, oito oportunidades e sete lacunas MM de produtos. Não eram 167 veículos nem 167 execuções.

[Matriz por projeção](receipts/planner-v2-m41-shadow-qa.json) e [captura QA com capabilities reais](receipts/planner-v2-m41-compatible-qa.json).

[Fechamento operacional e financeiro](receipts/planner-v2-m41-closure-qa.json) reúne os testes reais com rollback, hashes finais, migrations e a implantação efetiva. Os scripts de replay QA estão em [planner-v2-m41-qa-rollback.sql](../../scripts/agents/test/planner-v2-m41-qa-rollback.sql).

## Executor e contratos

ENTITY_SOURCE_RESEARCH_V1 reutiliza o Worker e Source Monitor existentes. Aceita MM/MMV sem produto ou MY, pesquisa de identidade em produto existente e SOURCE_OPPORTUNITY. Price e Spec têm objetivos e controladores independentes. Não cria produto, MY, finding de publicação ou identidade comercial.

A execução observa até três fontes do conector aprovado, conserva snapshots e recibos e registra aplicabilidade ainda não estabelecida. Tokens do modelo na URL apenas priorizam a busca; não provam identidade. Extração semântica, verificação temporal e proteções de origem existentes continuam aplicadas. Não se promete extração completa de Price/Spec a partir de uma simples observação.

O contrato é ZERO_PROVIDER: maximumProviderCalls=0 e maximumUsd=0; wire/USD de pedido pago e dados de aplicação são recusados. Uma chamada paga continua dependente dos contratos financeiros existentes. A nova capability não herda flags/lanes de pilotos ou priceBatch. Nenhum produtor/dispatcher V2 foi criado.

O recibo entityResearchReceipt foi incluído como metadado somente desse provider na projeção de escopo congelado. O teste reproduziu RUNTIME_SCOPE_IMMUTABLE antes da compatibilização e confirmou que a identidade continua imutável depois dela. Os RPCs reais de contexto e checkpoint foram exercitados em QA com um MM Volkswagen/Taos elegível, sob transação com rollback e lock de claim; não houve dispatch nem job persistido, fonte fictícia ou produto/MY artificial.

[Contrato puro](../../packages/core/src/agents/entity-source-research.ts), [adapter](../../packages/adapter-supabase/src/entity-source-research.ts), [handler](../../scripts/agents/entity-source-research-job.ts), [compatibilidade shadow](../../packages/adapter-supabase/src/planner-v2-m41-compatibility.ts).

Na leitura real QA, **294 combinações entidade/objetivo**, agrupadas em 39 linhas das cinco marcas, passaram na validação de escopo e admissão. Foram avaliadas em memória SQL, sem INSERT de jobs: 32 combinações MM, 98 MMV, 156 PRODUCT e oito oportunidades. Produto ativo privado usa is_active; MY/produto não são inventados para satisfazer contratos.

## Sete contratos legados

TERMINAL_PAID_NO_REPLAY_V1 correlaciona job, produto/MMV armazenados, autorização/request hash, um ALLOWED e reserva COMPLETED com custo medido. A leitura encontrou 12 recibos terminais, dos quais derivam as sete projeções antes bloqueadas por capability.

Essa certificação **não** comprova equivalência semântica da evidência atual, MY ou cobertura. O wire histórico não está congelado nesses inputs; não foi reconstruído. As sete projeções ficam WAITING_EVIDENCE/LEGACY_PAID_NO_REPLAY, com recuperação por nova evidência oficial. Não recebem uma nova chave paga por mudança de política, catálogo ou horário. UNKNOWN e execuções vivas não recebem essa certificação.

Portanto, a pendência técnica de tradução foi substituída por contrato verificável de preservação/no-replay; **adoção semântica para novo trabalho pago permanece bloqueada** enquanto não houver prova. COMPLETED não produz SATISFIED.

## Matriz de fencing

[Inventário integral de funções, consumidores, triggers e SHAs](receipts/planner-v2-m41-inventory-qa.json); [matriz de roots](receipts/planner-v2-m41-gates-qa.json); [recibos operacionais](receipts/planner-v2-m41-operational-qa.json).

| Fronteira | Antes | Depois |
| --- | --- | --- |
| Planner, poll, preflight, enqueues, inline canônico, RPCs e triggers legados | Autorizações dispersas, sem epoch comum | 93 guards externos ao bloco legado; drift de definição/ACL verificado antes da instalação |
| Checkpoint financeiro | Misturado ao fluxo de investigação | 1 root de settlement com validadores originais e append-only; sem nova autorização |
| agent_jobs, Watcher queue, handoffs | Proteções locais | Fence na gravação/claim/reabertura, com vínculo durável execução/epoch |
| Watcher source lease | Lease local | Aquisição/renovação cercadas; observação e liberação não viram nova execução |
| Reserva, autorização, permit e ALLOWED/COUNT_ALLOWED | Controles financeiros existentes | Mesmo preflight e ledger, acrescidos do fence global |
| Último transporte OpenAI | Gate global existente | Protocolo/epoch congelados; recusa impede o HTTP ao provedor |
| Settlement anterior | Custo real/UNKNOWN | Continua permitido sem reabrir claim, reserva ou send |
| Controlador V2 | Ausente operacionalmente | Continua proibido pela constraint física V1-only |

São oito triggers de fronteira física e 94 roots geridos: 93 de entrada e um checkpoint de recibo. Há 73 funções com escrita textual nas fronteiras inventariadas, inclusive settlement; sinks continuam protegidos mesmo quando um wrapper legado não é chamado. Não foram encontrados producers dinâmicos adicionais de jobs no inventário público. Dependências textuais não são apresentadas como análise estática completa de qualquer código futuro: novos roots exigem recertificação.

Untaged/legacy significa **V1/epoch 1**, nunca o epoch corrente. BOOTSY_PLANNER_AUTHORITY e BOOTSY_PLANNER_EPOCH permitem configuração explícita de implantação, fixada no boot. Não foram alteradas em QA. Valores parciais/inválidos são recusados; não existe atualização automática do token a partir do banco.

CAS é privado, compara epoch/revision e os incrementa. O service_role não recebeu acesso ao schema nem permissão de trocar autoridade. Nesta fase, não existe transição DRAINING/V2. Um rollback operacional futuro também precisará avançar epoch, conforme o plano M4.2.

O checkpoint financeiro aceita somente o mesmo job/claim e envelope, com adição imutável de mmvFlight, diagnóstico vinculado ao job e recibo limitado. Os validadores originais do RPC permanecem intactos. Isso permite registrar resposta de execução anterior; não permite mudar pedido, repetir send ou liberar UNKNOWN.

## Ledger e histórico

Frame **75036e8b-b4f1-4aaf-8c9f-c75a844bcd2a**, fotografia **31/12/2026 19:24:54 UTC**, COMPLETE: 5.028 itens íntegros, processados por funções com limite de 100. Nenhuma obrigação foi satisfeita por job/checkpoint.

Os **586 IDs** da M3 foram comparados um a um: zero adições, remoções ou trocas; zero projeções órfãs; WAITING_CAPABILITY=0. Há 585 obrigações no universo corrente e uma isenção explícita por saída do universo ativo, preservando o registro anterior. Permanecem 16 exposições financeiras, sete handoffs desabilitados e 21 associações de revisão pendentes no recorte corrente. Nada foi apagado ou arquivado para esconder bloqueios.

O RPC compartilhado qa_planner_v2_m3_snapshot agora devolve o contrato M4.1; capturas posteriores não reintroduzem o adapter obsoleto. Leitores preservam histórico e reconhecem o escopo entityResearch. Execução viva continua exigindo lease exato antes de adoção; um snapshot ou timestamp presumido não o substitui.

Eventos V1 posteriores à fronteira ficam duráveis para a próxima fotografia shadow; o frame não confirma fatos futuros. A M4.1 não instala um controlador autônomo V2 nem transforma esse backfill em despacho operacional.

No fechamento, frontierPending=0 e 45 eventos posteriores continuavam pendentes, preservados para a próxima captura. Não foram reconhecidos usando a fotografia anterior às execuções V1 naturais.

## Execução e finanças reais QA

Worker base anterior: 7644df116adf1f8c0b3d1f097964de872b977943. Pacote inicial M4.1 d5c5d5c32c3916c81816ee8def386a9a324228c4 implantado em ad71f32e-e67e-451d-b8f7-bc0d728f56e6. O pacote final **3a3a020cf121a3e7381c645aa7a22ecd771f19ac** foi implantado com SUCCESS em **4968b5fc-e678-46a8-b9ba-b711fecd3f11**; heartbeat do mesmo SHA anunciou ENTITY_SOURCE_RESEARCH_V1. O verificador final confirmou zero falhas de preflight/claim/registro em 60 segundos.

Web 07ac5427, Scheduler 54471b2c, Consumer 088acc7a e AI Worker 25448a15 mantiveram suas versões. Esses producers legados estão cercados como V1/1; não estão autorizados a continuar produzindo sob um futuro epoch V2. Seus rollouts compatíveis são pré-condição explícita da M4.2. Nenhuma branch/configuração de origem desses serviços foi sobrescrita.

Regressões reais com rollback: troca temporária para epoch 2 recusou Planner, Flight poll, Scheduler, claim e lease do Consumer, aumento de exposição e send antigo. Definições e ACLs conferidas. A transação foi revertida: **zero transições de autoridade persistidas**. O replay de um checkpoint financeiro histórico real funcionou após a troca temporária; recibo conflitante foi recusado. Nenhuma chamada paga foi necessária.

Quatro jobs **naturais V1** ocorreram no período: dois Spec BAIC e dois official-panel Price BAIC. O Worker registrou três fontes conhecidas e ausência de prova trim/MY; não apresentou isso como enriquecimento. Price observou PRO R$129.900 e MAX R$139.900, com published=false. São recibos reais de compatibilidade V1 sob os novos fences, não execução V2 nem prova de cobertura operacional das cinco marcas.

| Proteção | Antes | Depois observado |
| --- | --- | --- |
| Política 701 | f26160bda3d7b48fdaa3f23a174b2f32 | igual |
| Catálogo products | a11c3ff9c1fa3e7d352eced512c03123 | igual |
| Histórico de reservas | 07eb3c323de5b8023a7c610703b945ee | igual |
| Reservas / UNKNOWN | 86 / 16 | 86 / 16 |
| Períodos de preço publicados no universo | 66 | 66, conteúdo igual |
| Jobs | 1239 | 1243, quatro V1 naturais |
| Jobs entity-source-research / V2 | 0 / 0 | 0 / 0 |

Os jobs naturais têm receipt ZERO_PROVIDER, custo zero e nenhuma reserva necessária. Não houve chamada paga artificial. Daily USD 0,10, Monthly USD 10, orçamento por agente, Gate, concorrência global um, preflight, atribuição de custo, UNKNOWN e dedupe permanecem nos contratos existentes.

Railway verificou zero QA_GATE_POSTFLIGHT_FAILED em 60s e zero falhas de claim/registro no intervalo de 1.200s do deployment inicial. Não se infere disso uma distribuição de latência de jobs pagos ou ausência de timeout em toda carga futura.

## Migrations e rollback

Arquivos alinhados às versões efetivamente registradas em QA, sem reescrever o histórico do banco:

- [190122 — autoridade e fronteiras](../../supabase/migrations/20261231190122_qa_planner_v2_m41_authority_fence.sql).
- [191155 — pesquisa por entidade](../../supabase/migrations/20261231191155_qa_planner_v2_m41_entity_research.sql).
- [192433 — roots de entrada](../../supabase/migrations/20261231192433_qa_planner_v2_m41_entry_fences.sql).
- [193349 — leitura shadow comum](../../supabase/migrations/20261231193349_qa_planner_v2_m41_shadow_read_contract.sql).
- [193653 — flag canônica de produto ativo](../../supabase/migrations/20261231193653_qa_planner_v2_m41_product_active_scope.sql).
- [194535 — checkpoint financeiro](../../supabase/migrations/20261231194535_qa_planner_v2_m41_settlement_checkpoint.sql).
- [195129 — rejeição de lane legado](../../supabase/migrations/20261231195129_qa_planner_v2_m41_legacy_scope_guard.sql).
- [200233 — contexto PL/pgSQL preservado](../../supabase/migrations/20261231200233_qa_planner_v2_m41_guard_context.sql).
- [202419 — recibo versus escopo congelado](../../supabase/migrations/20261231202419_qa_planner_v2_m41_research_receipt_scope.sql).

A instalação inicial de entry guards recusou um formato de corpo legado; a transação inteira foi revertida. A versão final envolve o bloco original externamente, impedindo que um EXCEPTION antigo absorva a recusa. Nenhuma validação foi relaxada para passar o teste. A validação QA também detectou que PRODUCT usa is_active; a correção foi genérica e recebeu regressão para produto privado e oportunidade.

Rollback M4.1: retornar o Worker ao SHA anterior compatível com V1/1 e conservar fences, histórico e settlement. Não reduzir epoch, restaurar catálogo por snapshot, remover outbox/ledger, repetir sends ou zerar UNKNOWN. Qualquer rollback de autoridade após um corte futuro exige DRAINING e epoch novo; ver plano M4.2.

Tabelas privadas têm RLS deny-by-default e grants diretos revogados. O advisor não apontou WARN/ERROR no novo schema; INFO de RLS sem políticas é deliberado ([referência](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy)).

## Testes e limites do aceite

- **94 testes TypeScript dirigidos**: 32 core, 47 adapters, 13 transporte OpenAI com mocks e dois handler.
- **22 cenários Postgres isolados**, incluindo dois clientes disputando claim, CAS, rollback, replay, crash/reserva, UNKNOWN, roots reais, checkpoint após epoch, cinco marcas, recusa de flags legadas e o contrato completo de contexto/checkpoint do novo provider. A checagem de autoridade preserva FOUND/ROW_COUNT do bloco original. [Recibo](receipts/planner-v2-m41-postgres-tests.json).
- **15 regressões de ledger/rehearsal M3 reexecutadas em isolamento**, incluindo corte e rollback simulados sem jobs ou reservas. [Recibo separado](receipts/planner-v2-m41-authority-rehearsal.json), preservando o recibo histórico M3. Não foram iniciadas duas instâncias Railway para simular carga; a concorrência foi ensaiada por dois clientes PostgreSQL.
- Testes reais QA de escopo/admissão e negação com rollback; receipts financeiros, snapshots e heartbeat preservados.
- pnpm typecheck e pnpm build passaram. pnpm lint mantém sete erros preexistentes; pnpm test global mantém nove falhas preexistentes no core. Formatação global conserva pendências anteriores; resultado final no recibo de validação. Não se declara CI global verde.
- Lint e formatação dirigidos passaram; format:check global mantém 399 arquivos anteriores. [Recibo de validação](receipts/planner-v2-m41-validation.json) e [runtime final](receipts/planner-v2-m41-runtime-final-qa.json).
- Node local 24.18.0, enquanto o projeto declara 22.x; não foi alterada a versão do projeto.

**Parecer:** preparação M4.1 entregue, com V1 única autoridade e V2 sem despacho. Os sete legados têm contrato terminal/no-replay certificado e aguardam evidência; não têm autorização de reexecução paga por equivalência presumida. Pesquisa pré-produto está instalada e anunciada, mas nenhum job desse novo provider foi disparado artificialmente. Adoção de leases vivos, fábrica operacional do ledger, rollout dos demais producers, DRAINING/cutover e observação de janela V2 pertencem à M4.2 e exigem aprovação separada.

Git revisado: o pacote do Worker foi isolado e versionado a partir do SHA efetivo, preservando as alterações anteriores no worktree de entrega. Alterações posteriores de migrations/documentação não mudam o SHA de runtime confirmado acima. Não houve alteração em Legacy ou publicação do Web.
