# M4.2B.2 - QA installation & final preflight

**NO-GO: instalacao abortada antes da primeira escrita QA.** O preflight encontrou perda de capacidade operacional no candidato Worker. Nenhuma migration, configuracao, variavel, source ou deployment QA foi alterado. Nenhum DRAINING/CAS, abertura de guarda ou operacao V2.

Referencias: [M4.2A.4 funcional](PLANNER_V2_M42A4_QA.md), [proposta de corte](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md), [M4.2B.1 inerte](PLANNER_V2_M42B1_ARTIFACT_QA.md) e [preflight de distribuicao](PLANNER_V2_M42B_ARTIFACT_PREFLIGHT.md).

## Bloqueio comprovado

`WORKER_RUNTIME_CAPABILITY_DRIFT_CHROMIUM`:

- O Worker QA atual registrou em 01/01/2027 00:32:59 UTC: `COMMERCIAL_BROWSER_CONFIG`, executable `/usr/bin/chromium`, deployAptPackages incluindo `poppler-utils chromium`. A leitura atual de configuracao ainda mostra Railpack, variavel `RAILPACK_DEPLOY_APT_PACKAGES` e startup `s28-price-worker-startup.ts` seguido do Worker.
- A receita congelada `5047ff71a5d11ce192853965895b2c7f0bb0de95`, `Dockerfile.worker`, usa Node bookworm-slim, pnpm frozen-lockfile e build Web, sem instalacao de Chromium. A configuracao de pacotes do builder Railpack nao constitui instalacao desse binario na receita Docker auditada.
- Uma sonda no artefato local certificado `bootsy-m42a4-worker:4bf9c21c...`, com **--network none**, entrypoint Node e sem agentes, retornou Node v22.24.0, `/usr/bin/chromium=false` e `/usr/bin/chromium-browser=false`.
- O [coletor controlado](../../scripts/agents/commercial-controlled-browser.ts) procura esses executaveis e rejeita renderizacao com `CONTROLLED_BROWSER_UNAVAILABLE` quando nao encontra um. A dependencia registrada e playwright-core; nao ha passo de instalacao de navegador na receita.

A sonda foi no artefato local, nao no filesystem das imagens Railway ja removidas. O log QA positivo, a receita congelada e a sonda negativa documentam a falta de paridade operacional comprovada; nao se inventou uma inspecao remota. A homologacao M4.2B.1 foi explicitamente inerte e nao executou esse coletor, portanto nao comprovava essa capacidade.

Instalar agora preservaria o fonte, mas nao a capacidade de renderizacao existente. Isso acionou a instrucao **qualquer drift nao resolvido: ABORTAR**. Nao houve instalacao ad hoc de pacotes, alteracao da release congelada ou remocao de wrappers para fazer o deployment passar.

## Baseline QA capturada

Leitura principal em **02/01/2027 03:43:11 UTC** (00:43 BRT), complementada por leitura de protecoes e contagens em 03:45 UTC:

| Controle | Resultado |
| --- | --- |
| Autoridade | V1 / epoch 1 / revision 1 |
| Politica | 701; hash f26160bda3d7b48fdaa3f23a174b2f32, preservado |
| Catalogo products | Hash a11c3ff9c1fa3e7d352eced512c03123, preservado |
| Financeiro de reservas | 88 reservas; hash 80bcc5be3ffeba4e50b9148f931a94e7, preservado |
| UNKNOWN / PENDING | 16 UNKNOWN; zero reservas PENDING |
| Handoffs | Sete, zero dispatch_enabled |
| Guarda V2 | Fechada; hash aa2550aa103ddfb5b358548255ba07f4; excecao incondicional M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN |
| Roots | 96 registrados, zero drift de definicao |
| Shadow | COMPLETE; 599 obrigacoes; zero eventos pendentes e zero drift de projecao |
| Outbox | 5381 eventos totais; nao confundidos com pendentes |
| Jobs | 1314 COMPLETED, 123 FAILED; nenhum QUEUED/RUNNING na leitura |
| Watcher jobs | 115 COMPLETED; nenhum QUEUED/RUNNING na leitura |
| Revisoes qa_review_readiness | 49 INVESTIGATING, seis DECIDED, uma HUMAN |
| Decisoes agent_reviews | 47 registros; resumo/hash capturado, sem alteracao |
| Operacao V2 | Zero bindings, leases e dispatch receipts |
| Fronteira REST | authenticator: statement_timeout/lock_timeout 8s, pre-request existente |
| Schemas privados | USAGE false para anon, authenticated e service_role; auditoria por RPC nao foi concluida |

Hashes de subconjuntos e handoffs constam como nova baseline, sem comparacao automatica com recibos que possam usar outra serializacao. O hash financeiro integral e o catalogo usam a mesma consulta historica e conferem. Contagens de readiness e decisoes sao universos diferentes; nao se declarou revisao resolvida apenas por job COMPLETED.

Os cinco servicos continuam nas mesmas branches/deployment IDs da M4.2B.1 operacional, sem staged changes. Nenhum secret foi lido ou alterado. [Baseline, configuracao e log do navegador](receipts/planner-v2-m42b2-preflight-abort.json).

## Assets e migrations

Os **17 hashes dos blobs Git** das migrations conferem com `ops/planner-v2/m42a4-migrations.json`, na ordem aprovada. Dockerfiles/ignore tambem tiveram seus hashes capturados e nao foram modificados. [Auditoria de hashes](receipts/planner-v2-m42b2-release-hashes.json).

Essa verificacao de integridade nao equivale a instalacao. Nao foi executado apply_migration/DDL nem qualquer funcao de CAS. A consulta de historico de migrations foi somente leitura. O processo parou no gate de compatibilidade antes de grants/roots por consumidor, disposicoes individuais e homologacao de todos os overrides.

## Matriz de entrega

| Item | Estado |
| --- | --- |
| Integridade dos 17 assets e receitas | PASS local Git |
| Baseline de autoridade/politica/catalogo/financeiro | PASS da leitura |
| Capacidade operacional Worker preservada | NO-GO: navegador nao provisionado pela receita |
| Auditoria integral ACLs/roots/overrides | PARCIAL; nao declarar PASS |
| Aplicacao de migrations aprovadas | NAO EXECUTADA |
| Instalacao dos cinco candidatos QA | NAO EXECUTADA |
| Provas positivas V1 nos novos deployments | NAO EXECUTADAS |
| Disponibilidade viva de rollback V1/5 | PENDENTE; nao depender dos servicos temporarios excluidos |
| M4.2B.3 | NAO PRONTA para solicitar aprovacao de corte |

## Recuperacao necessaria

Antes de repetir a instalacao, preparar uma revisao rastreavel da receita que preserve as dependencias de sistema realmente usadas pelo Worker. Inventariar tambem os outros binarios exigidos pelos executores; o log cita poppler-utils, mas sua necessidade/ausencia nao foi declarada comprovada por esta sonda.

Homologar os novos artefatos e demonstrar, sem provider pago ou endpoint operacional, que o navegador controlado inicia e processa uma pagina fixture local com suas restricoes. Conferir wrappers, Gate e perfis explicitos; atualizar hashes/digests e alvo de rollback. Isso e uma nova embalagem a revisar, nao mutacao silenciosa das imagens certificadas.

Depois, repetir o preflight completo e a baseline viva antes de aplicar qualquer migration. Nao basta dispensar o browser ou aceitar o erro como estado normal para instalar. Preservar as validacoes de origem, identidade, financeiro e publicacao existentes.

## Validacao e preservacao

Nesta tentativa: consultas QA/Railway somente leitura, hashes de 17 migrations e receitas, inspecao Node local sem rede e validacao dos documentos/JSON. Nao houve alteracao de codigo ou runtime; suite completa nao reexecutada. A prova positiva dos novos servicos em QA permanece ausente, explicitamente.

QA permanece V1/1/rev1, politica 701 e guarda fechada. Zero dispatch/reserva/send V2 causado por esta tentativa. Production e Legacy intactos. **M4.2B.2 incompleta; nao se solicita aprovacao M4.2B.3 enquanto o bloqueio permanecer.**
