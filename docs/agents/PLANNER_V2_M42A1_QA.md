# Planner V2 — M4.2A.1: recuperação operacional em QA

31/12/2026. Referência: [M4.2A](PLANNER_V2_M42A_QA.md). V1/epoch 1/revision 1 permanece a única autoridade operacional. A guarda `M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN` permanece incondicional. Nenhum DRAINING, M4.2B, despacho, reserva ou send V2 foi executado. Política 701, UX, Production e Legacy preservados.

## Causas raiz e correções

| Fronteira | Antes | Correção compartilhada | Evidência e limite |
| --- | --- | --- | --- |
| PAID_PREFLIGHT | Claim completo e vários planejamentos pagos compartilhavam o deadline de 8s; timeout revertia também o cursor | Alternância durável claim/paid; paid dividido em quatro fases limitadas, uma por RPC | Quatro fases com service_role em QA/rollback: 116,743 / 203,215 / 243,416 / 72,778 ms; timeout de 8s mantido |
| Ledger | 988 eventos e 30 divergências do retrato M4.2A; atualização dependia de comando pontual | Consumidor de metadados no Worker existente, chunks de até 100, lease, snapshot congelado, retomada e retry; mesmo motor M3 | Ciclos reais concluídos desde 22:53Z, fronteira zerada; novos eventos continuam acordando o consumidor |
| Contratos | Apenas ENTITY_SOURCE_RESEARCH gerava envelope V2; demais executores sem fábrica certificada | Registro versionado de nove contratos, builders canônicos, preview somente leitura, envelope financeiro existente | Fonte/identidade insuficiente bloqueia a requisição; registro não autoriza execução nem publicação |
| Evidência de investigação | Adapter mantinha UNMAPPED mesmo com capacidade disponível | Inspeção determinística limitada, prova de origem ligada a fatos/escopo/snapshot/hash e reavaliação automática | 80 projeções antes READY passam a WAITING_EVIDENCE; não se inventa fonte, MY ou satisfação |
| Epoch financeiro | Entrada financeira e contexto do executor não distinguiam vínculo V2 | Job/lease/boot/SHA/epoch exatos em admissão e Gate; transporte assíncrono do contexto ao banco | Contexto não é enviado à OpenAI; novo pedido/reserva/send exige preflight existente |
| Settlement/crash | Recuperação poderia perder checkpoint antes do fechamento | Settlement antes de encerrar RUNNING; uso conhecido reconciliado; sem resposta permanece UNKNOWN; lease terminal acompanha job | Testes transacionais reais QA com V1/1; execução V2 continua proibida |
| HTTP / RPC STABLE | Novo fence tentou FOR SHARE dentro de transação read-only, causando 25006/HTTP 405 na partida | Em transação realmente read-only, mesma validação de token sem row lock; em gravação, FOR SHARE até commit | Falha reproduzida e corrigida; PostgreSQL impede mutação na transação read-only; epoch obsoleto continua recusado |

O preflight não foi removido nem substituído por orçamento local. `qa_agent_spend_admit_job` revalida envelope e orçamento sob lock global mesmo quando chamado internamente. ACL de owner foi preservada: service_role não ganha acesso direto ao helper privado. Reservas UNKNOWN anteriores não viram saldo livre ou custo zero.

## Contratos de execução

| Capability | Builder / executor existente | Financeiro / aplicação |
| --- | --- | --- |
| ENTITY_SOURCE_RESEARCH@V1 | Pesquisa oficial por MM/MMV/PRODUCT/oportunidade compatível | ZERO_PROVIDER; pré-produto sem inventar produto/MY |
| existing-brand@V1 | Cards oficiais por BRAND | Pedido limitado; preflight obrigatório |
| existing-mmv@V1 | Cards oficiais de versão por MM canônico | Pedido limitado; sem identidade por rumor |
| existing-my@V1 | Evidência oficial de MY por MMV/produto | Não presume MY pelo produto ativo |
| existing-fipe@V1 | Executor FIPE canônico existente | ZERO_PROVIDER; cooldown e revisão preservados |
| existing-price@V1 | Pesquisa Price existente | Fonte/escopo exatos; extração determinística precede AI |
| existing-spec@V1 | Pesquisa Spec existente | Fonte/escopo exatos; independente de Price |
| EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1 | Binding único produto/MY existente | Spec research zero; Price conforme envelope pago |
| EXISTING_DOMAIN_REVIEW@ACTIONABLE_REVIEW_V1 | Decisão humana no fluxo existente | Não é um job; aplicação exige revisão válida |

`PLANNER_EVIDENCE_V1` de investigação contém `purpose=INVESTIGATION_NOT_APPLICATION`, `applicationAuthorized=false`, fatos canônicos, hash do snapshot e validade. Não adiciona coverage proof, MY aplicável ou permissão de publicação. Fonte ausente, expirada, alterada ou não vinculada mantém WAITING_EVIDENCE e recuperação por nova evidência/reavaliação. Históricos pagos não são certificados como evidência equivalente atual: os sete contratos terminais continuam no-replay. Não se adotam automaticamente jobs V1 em leases V2; jobs V1 vivos exigem drain em fase futura autorizada.

## Serviços e roles

| Serviço QA | SHA / implantação | Homologação nesta fase |
| --- | --- | --- |
| Web | 07ac5427f750c586ac86377d63cf149419652ff6 | Mantida; health HTTP 200. Fence testado como anon/authenticated/service_role, sem ampliar ACLs de RPC |
| Worker | ed93858dd6cad37c2500ac03f31f3e9fbc16d1d9 / 47e3662f-459b-4027-ad60-4fa12462d9da | SUCCESS; partida negativa do Gate e retomada automática do ledger; V1/1 |
| Scheduler | 54471b2cfa40ef15d537f0d94cc99acc9bdb9454 | RPC real service_role em rollback: WAITING_SCHEDULE, inserted=0, aiCalls=0; política preservada |
| Consumer | 088acc7ad4f4e78a6d0d8b22c3a1a7e07ec5555c | Execução natural anterior concluída; claim real retorna 0 fora da janela; sem enqueue artificial |
| AI Worker legado | 25448a1558325e7d65d12bab3ee3e133e2c59415 / 5daf4f35-b245-40b3-9d81-8ff9169be639 | Continua LEGACY_PAUSED; teste de partida aceita negações válidas atuais. watcher_ai_claim_revision retorna 0; análise autorizada pertence ao caminho Flight integrado |

Os serviços não descobrem/adotam automaticamente um epoch novo. Requests antigos sem token continuam identificados como V1/1. A proteção HTTP adiciona validação às gravações; GET/HEAD/OPTIONS permanecem leitura. Settlement de autorização já existente não exige nova admissão e mantém seus validadores originais. O contexto exato de lease é exigido para execução futura vinculada V2.

Verifier Worker `00b9c4ac-37c6-4ed6-8390-29a5200b7e03`: VERIFIED, zero linhas de falha de startup/claim/shadow/57014 em 120s, 28 linhas observadas. Verifier AI `86095c32-40d3-4fe3-9b1d-8d9320ae600d`: VERIFIED, zero falhas de partida/tentativas positivas de provedor em 60s. O primeiro deploy ed93858 falhou por HTTP 405 antes da migration de read-only; não é homologação aprovada. Seu verifier anterior não incluía falha de startup e retornou zero matches mesmo com processo parado: esse resultado foi descartado como prova de saúde. A homologação usa o deploy corrigido e recibos do banco.

## Ledger e cobertura

[Comparação reproduzível](receipts/planner-v2-m42a1-comparison-qa.json): 707 projeções canônicas, 541 owners canônicos; 52 produtos continuam no universo. Antes/depois do contrato de evidência: READY 365→285, SATISFIED 201→201, WAITING_EVIDENCE 54→134, WAITING_DEPENDENCY 86→86, WAITING_HUMAN 1→1. Zero decisões bloqueadas sem recuperação. Reduzir READY aqui corrige falsa prontidão; não comprova enriquecimento de veículo.

O universo de histórico mantém 586 obrigações persistidas, incluindo obrigações fora do frame atual com isenção de escopo fundamentada, 16 exposições financeiras, sete handoffs desabilitados e revisões sem associação canônica. Não foram apagados IDs ou decisões para obter convergência. A contagem atual de owners em um frame pode diferir do total histórico persistido.

| Marca | Projeções atuais | Owners canônicos atuais | READY | WAITING_EVIDENCE | SATISFIED |
| --- | ---: | ---: | ---: | ---: | ---: |
| BAIC | 41 | 31 | 17 | 8 | 16 |
| GWM | 152 | 126 | 75 | 27 | 28 |
| Jeep | 254 | 200 | 99 | 43 | 59 |
| Kia | 32 | 22 | 10 | 6 | 16 |
| Volkswagen | 228 | 162 | 84 | 50 | 82 |

Os demais estados estão discriminados na matriz JSON. READY em shadow não concede admissão, orçamento ou despacho. Cobertura semântica não foi creditada pelo número de jobs concluídos.

A reconciliação é assíncrona: não há promessa de zero eventos entre cada mutação e o próximo ciclo. A comparação válida é entre a projeção e o mesmo snapshot/frame, com fronteira e próximo ciclo observáveis. Horários/retries vencidos após a captura geram uma nova avaliação. Eventos durante o ciclo permanecem pendentes para o seguinte, sem recibo falso de processamento.

[Recibo operacional final](receipts/planner-v2-m42a1-operational-qa.json), 23:56:22Z: pendingEvents=0, projectionDrift=0, rootDrift=0 nos 96 roots, bindings=0, leases=0 e dispatchReceipts=0. O ciclo `3cda4388` foi retomado pelo novo boot e concluído às 23:52:30Z, deixando corretamente os três eventos posteriores à sua captura. O ciclo automático seguinte `af39bdd8` capturou esses eventos às 23:52:32Z, processou 5.089 itens e consumiu os três às 23:56:04Z. Essa sequência comprova recuperação e convergência após mudança real de capability, sem backfill manual.

Hashes finais iguais à linha de base: política `f26160bda3d7b48fdaa3f23a174b2f32`, catálogo `a11c3ff9c1fa3e7d352eced512c03123`, reservas financeiras `07eb3c323de5b8023a7c610703b945ee`. Permanecem 86 reservas e 16 UNKNOWN. Não há jobs V1 vivos na amostra final; nenhuma adoção de lease histórico foi inventada.

## Finanças e testes

[Recibos financeiros QA](receipts/planner-v2-m42a1-financial-qa.json), sempre em rollback, providerCalls=0:

- Producer/claim V1 existentes admitiram envelope de USD 0,001904 após preflight; helper direto service_role negado e valor arbitrário recusado.
- Gate ALLOWED uma vez; repetição ALREADY_ATTEMPTED; epoch obsoleto PLANNER_AUTHORITY_STALE.
- Sem resposta, reserva UNKNOWN com custo null; com fixture explícita de uso simulado, settlement de USD 0,000056 e fechamento idempotente.
- Nenhuma chamada paga real foi feita para demonstração. Uso simulado não é recibo de provedor. Os 86 registros financeiros e 16 UNKNOWN históricos foram preservados pelo hash.

Regressões executadas: 18 cenários PostgreSQL de admissão/claim/fencing/concorrência/replay/rollback/crash/epoch/read-only e cinco marcas; oito cenários de fases do preflight e lease shadow; sete testes do adapter, sete de autoridade/contexto e 14 do Gate. Os containers isolados não têm rede. Substituição da guarda operacional existe somente no harness descartável, nunca no QA implantado. Fixtures não substituem os recibos de execução real do Worker e testes financeiros de role.

Validação obrigatória: typecheck e build passaram. `pnpm lint` mantém sete erros prévios no core; `pnpm test` mantém nove falhas prévias, com 1.748 testes passando no core; a execução do turbo para nesse pacote. `pnpm format:check` mantém 399 arquivos do passivo global; arquivos novos desta entrega foram formatados. Não foi feita limpeza ampla fora do escopo. Node local 24.18 difere do engine 22 solicitado; deploy Railway usa seu runtime configurado.

Security advisor consultado após as migrations: tabelas privadas continuam deny-default, RLS e sem USAGE direto para service_role. O hook definer aparece nos avisos de execução anon/authenticated porque precisa validar requisições dessas roles; sua chamada não retorna dados nem concede mutação. Os grants de dispatch permanecem negados. Demais avisos de extensões/Auth/definers preexistentes não foram modificados nesta tarefa. Referências: [RLS sem policy](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy), [definer acessível](https://supabase.com/docs/guides/database/database-linter?lint=0028_anon_security_definer_function_executable). Isso não é uma certificação global de segurança do projeto.

## Migrations e rollback

Migrations QA aplicadas, sem reescrever histórico:

1. 20261231224110 — preflight progressivo.
2. 20261231224307 — consumidor shadow contínuo e leases de metadados.
3. 20261231231756 — contratos/bindings financeiros e recuperação dos executores.
4. 20261231232441 — contexto de request e lease, determinístico antes de pago.
5. 20261231233937 — adapter de evidência e inspeção limitada.
6. 20261231234350 — retorno booleano da inspeção negativa, sem auto-loop.
7. 20261231234836 — compatibilidade com transação read-only, preservando fencing de gravações.

Rollback operacional: retornar Worker ao commit 4e2400b3 para conservar o consumidor contínuo anterior e suspender apenas o wiring futuro de executores; ou ao 3a3a020c anterior a M4.2A.1 para rollback completo do runtime, após conferir ausência de jobs RUNNING/reservas PENDING. Não reduzir epoch, apagar registros, reabrir UNKNOWN ou reenviar pedidos. Não executar esse rollback como parte da homologação.

Rollback SQL deve ser nova migration com CAS/hash sobre as definições anteriores capturadas, mantendo tabelas/recibos/histórico. Se remover o hook HTTP, restaurar a configuração anterior do authenticator com reload config; os fences físicos/RPCs continuam necessários. Preservar statement_timeout/lock_timeout de 8s. Não remover a correção read-only enquanto o hook estiver ativo. A reversão de contratos não pode invalidar settlement de exposição já registrada.

## Matriz GO / NO-GO

| Critério | Parecer |
| --- | --- |
| Timeout 57014 PAID_PREFLIGHT sob limite original | Corrigido; fases medidas e observação natural sem novo erro na janela auditada |
| Convergência contínua / replay / lease de consumidor | Implementado e executado no Worker real; checkpoint e fronteira observáveis |
| Builders dos agentes existentes e investigação pré-produto | Contratos implementados; ausência de fonte permanece bloqueio de dados, nunca fabricação |
| Preflight/reserva/Gate/settlement/UNKNOWN/epoch | Testes QA transacionais e regressões isoladas; zero envios pagos de demonstração |
| Cinco serviços e roles atuais V1/1 | Homologação limitada aos caminhos autorizados acima; nenhuma ativação V2 |
| CI integral verde | NO-GO: passivo anterior de lint/test/format ainda presente |
| Send pago real V2 e adoção de jobs V1 vivos | NÃO EXECUTADOS; proibidos nesta fase, sem alegação de homologação operacional V2 |
| DRAINING / M4.2B / cutover | NO-GO: não autorizado; guarda operacional continua fechada |

Este relatório não transforma testes isolados em PASS global. A aptidão para eventual corte exige nova aprovação, critérios de CI resolvidos/aceitos e ensaio autorizado de transição; nenhuma dessas decisões foi antecipada.
