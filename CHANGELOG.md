- QA: record M4.2B.2 preflight abort for Worker browser capability mismatch before migrations or installation; preserve live QA and capture baseline/hash receipts.

- QA: certify five Railway Git/Dockerfile artifacts in inert mode, trace runtime hashes/digests and configuration, prove explicit V1/5-before-start rollback, record redeploy variable semantics and measured resource cost; remove temporary services. No operational QA changes or cutover.

- QA: record M4.2B.1 NO-GO isolation preflight with read-only service receipt. No resources or operational changes; Railway build and rollback certification remain blocked.

- QA: document alternative Railway Git/Dockerfile distribution, artifact provenance, per-service differences, cost and isolated certification/rollback gates. No operational changes; M4.2B remains NO-GO.

- M4.2B.0 - NO-GO: Railway workspace Hobby, sem recurso de registry privado (requer Pro); credenciais GHCR de publicacao/leitura nao estabelecidas. Cinco imagens locais 4bf9c21c preservadas e conferidas; nenhum rebuild/push/login/deploy/source change/CAS/migration. Plano local inativo com cinco servicos e 25 perfis de epoch, URIs somente propostas. QA V1/1 e politica 701 preservados. Ver docs/agents/PLANNER_V2_M42B0_IMAGE_DISTRIBUTION_QA.md.

- QA - 01/01/2027: M4.2B interrompida antes da etapa 1 por falha do gate de distribuicao remota dos candidatos certificados. Hashes locais conferem; nenhum deploy/migration/CAS. Recibos QA reais preservam V1/1, politica 701, 16 UNKNOWN e sete handoffs OFF. Sem alteracao executavel, Production ou Legacy. docs/agents/PLANNER_V2_M42B_QA.md.

- QA · 01/01/2027: ensaio nativo M4.2A.4 comprovou Brand com outcome verificado e revelou starvation por recusa FIPE não persistida e IDLE. Correções candidatas compartilham negativas de preparação, reutilização segura do frame e resolução nativa do proprietário MMV único. SQL e 19 testes de adapter passaram; certificação operacional completa permanece pendente. Sem alteração do QA.

M4.2A.4 conclu?da na prepara??o: C1?C5 certificados em isolamento; 48 jobs/48 outcomes, nove contratos, revis?o humana, cinco imagens imut?veis SHA 4bf9c21c, CAS 1?2?3?4?5 e rollback funcional dos cinco servi?os com pilha completa. CI: 3.981 PASS/19 skips, lint/typecheck/build PASS; d?vida exata de 362 arquivos sem nova falha, regra mantida. QA somente leitura: V1/1/rev1, pol?tica 701, finan?as/cat?logo e 16 UNKNOWN/sete handoffs intactos; zero execu??o/reserva/send V2. Pacote M4.2B pronto para decis?o, n?o autorizado/executado. Ver docs/agents/PLANNER_V2_M42A4_QA.md.

Prova intermedi?ria M4.2A.4 (n?o ? aceite final): os oito contratos de jobs e a revis?o humana executaram no mesmo Worker/PostgREST isolado, com outcomes verificados e FIPE nas cinco marcas. A revis?o MY revelou ?ndice factual dependente do tick V1: candidata 13 extrai o mesmo validador limitado a quatro alvos, preserva o wrapper V1 e integra a atualiza??o de metadados ? reconcilia??o shadow. Nenhum job produtor legado ? chamado. Rejei??o pelo reposit?rio Web e decis?o retida foram observadas. CI completo anterior ? ?ltima mudan?a: 3.979 PASS/19 skips hist?ricos; repetir ap?s consolida??o. As imagens finais e o ensaio completo de epochs ainda n?o est?o certificados. QA somente SELECT, V1/1 e pol?tica 701.

Atualiza??o operacional M4.2A.4: doze migrations candidatas, nenhuma aplicada em QA. Ensaios reais identificaram o guard futuro incompat?vel com transa??es somente leitura, cart?es de identidade fora do escopo, contexto FIPE sem revis?o sem?ntica e igualdade literal de marca. Corre??es locais preservam a guarda QA fechada, integridade, ACLs e controles financeiros. SQL isolado validou oito escopos can?nicos, sete cart?es, tr?s verifica??es de contexto e sete compara??es de marca. Os nove contratos e imagens finais continuam N?O certificados; M4.2B permanece NO-GO.

- QA · 01/01/2027: M4.2A.4 candidata corrige retry/next_ready, negativas duráveis de orçamento, fencing administrativo, handoff Price/Spec e projeção do outcome nativo com comprovação financeira. Retorno funcional dos cinco serviços a V1/epoch novo comprovado em isolamento; nove contratos nativos ainda pendentes. UNKNOWN e bloqueios de execuções pagas sem binding preservados. CI anterior: 3.966 testes; nova regressão do adapter: nove PASS. Dívida histórica de 362 arquivos documentada sem alterar regra. Nenhuma migration/deploy/cutover no QA. Ver docs/agents/PLANNER_V2_M42A4_QA.md.

- QA · 01/01/2027: candidato local Planner V2 M4.2A.3 integra Web/Worker, ciclo de reconciliação/admissão cercado, leitura V1/V2 versionada, recuperação de admissões e fatos separados de execução. FIPE/MY independentes no produtor real. Suíte completa, lint, typecheck, build e ensaios SQL passaram; formatação histórica e homologação integral de binários/Watcher/rollback permanecem NO-GO. Sem deploy, migration aplicada ou troca de autoridade. Ver docs/agents/PLANNER_V2_M42A3_QA.md.

- QA · 31/12/2026: validação compartilhada de contexto e temporalidade impede NEW_VERSION por menção histórica, campanha expirada ou rodapé. Reconciliação inclui catálogo inativo; histórico e decisões preservados, sem fusões de versões. Worker existente e migration QA 20261231180711; política 701 e M3 preservados. docs/agents/SOURCE_SEMANTIC_VALIDATION_QA.md.

- QA · 30/12/2026: agenda Watcher compartilhada respeita política 701, autoRun e quatro janelas locais; sinal de alteração e checkpoints cobrem MM/preço/Spec/snapshot. Remove pré-requisito FIPE artificial de Price/Spec, classifica 429 com cooldown compartilhado e expõe cobertura somente leitura dos 52 produtos. Validações, história e finanças preservadas; lacunas/aceite externo pendentes documentados em docs/agents/AUTONOMY_COVERAGE_QA.md.

- QA ? 29/12/2026: proje??o de investiga??es usa contrato reconciliado ao vivo; di?rio somente hist?rico. Auditoria de todas as entidades eleg?veis e SQL com rollback, fun??es de integridade intactas. docs/agents/LIVE_REVIEW_PROJECTION_QA.md.

- QA · 29/12/2026: Price recupera aplicabilidade de MY em evidências oficiais complementares, mantém o finding e permite confirmação inline e rejeição sem MY. Worker2312f27/Web b7dd9dd em QA; H6 1165 recuperado para MY2027 sem publicação automática. Admissão limitada por ciclo elimina timeout observado, mantendo controles financeiros. SQL operacional/rollback validados; recibos em docs/agents/PRICE_MY_APPLICABILITY_QA.md.

- QA · 29/12/2026: consolidação de admissão normal/compatibilidade, isolamento dos gates priceBatch/fipePilot, escopo imutável e diagnóstico de falhas. Spec multimarcas no Worker existente com fontes verificadas, checkpoints e revisão humana. Inventário, limites e rollback em docs/agents/RUNTIME_GATES_CONSOLIDATION.md.

- QA · 29/12/2026: compatibilidade de revisão entre official-panel e commercial-source, com integridade gzip/snapshot, segmentação por versão e prova comum na RPC existente. Recupera o finding Ora 5 BEV58 sem novo finding ou decisão automática. Regressões SQL/Web e recibo em docs/agents/COMMERCIAL_PRICE_REVIEW_COMPATIBILITY.md.

- QA · 29/12/2026: descoberta comercial multimarcas com captura original, extração HTML/JSON/PDF, browser controlado, consolidação e revisão canônica. Cinco marcas executadas pelo Worker existente, correção de aliases e timeout do poll; política 696 e dados protegidos preservados. Recibos em docs/agents/COMMERCIAL_SOURCE_INTELLIGENCE_RESULTS.md.

- QA · 28/12/2026: Price investiga automaticamente após MMV/FIPE/MY pelo
  Worker e Gate existentes, com reserva atômica, limites e revisão separados.
  Mantém permits legados restritos, dedupe semântico e retry de orçamento.
  Execução real do produto 1173 e recibo financeiro documentados em
  docs/agents/PRICE_AUTONOMOUS_CHAIN_RESULTS.md.

- QA · 25/12/2026 · Revisões: arquivo operacional auditável separado das
  decisões humanas; histórico somente leitura e novo ciclo sem repetição de
  evidência inalterada. Protege registros arquivados contra nova aprovação.
  Preserva catálogo, provenance, finanças, checkpoints e política 696.
  Recibo: docs/agents/REVIEW_QUEUE_ARCHIVE_RESULTS.md.

- QA · 25/12/2026 · MY-only publicado em Web e Worker. Template e guias de
  importação alinhados; revisões históricas ocultam metadados aposentados.
  Dados e política preservados. Aceite visual e timeout PAID_PREFLIGHT ainda
  pendentes; recibo em docs/agents/MODEL_YEAR_ONLY_RESULTS.md.

- QA · 25/12/2026: remove ano de produção do contrato operacional, formulários,
  catálogo, comparação/PDF, importação e agentes. Preserva os 19 NULL, dados
  históricos, Specs, preços, FIPE forward-only e política 696. Migration
  20261225231109; ver docs/agents/MODEL_YEAR_ONLY_RESULTS.md.

- Flight Control · 25/12/2026 · QA: remove matriz oculta marca-agente e listas
  de agentes nas marcas; preserva globais, Gate, budget e guardas. Revisão 696,
  migração 20261225152942. Ver docs/agents/FLIGHT_ACTIVATION_RESULTS.md.

- 28L Hotfix · 24/12/2026 · QA: elimina cálculo histórico não limitado de
  fingerprints, limita/retoma reavaliações com cache e preserva erro por item.
  Proposta FIPE materializada, índices da identidade histórica e recuperação
  coalescida de checkpoints. SQLSTATE/etapa e duração do poll em logs seguros.
  Treze jobs reais automáticos observados; catálogo, decisões e reservas preservados.
  Provas e limitações: docs/agents/S28L_HOTFIX_RESULTS.md.

- 28K · 23/12/2026 · QA · MSRP

A descoberta FIPE compara o MY com o maior ano associado ou registrado em produtos equivalentes, inclusive históricos. A primeira criação usa só o maior MY comprovado. A consulta de vínculos confirmados reutiliza o Planner e o limite de requisições. [Regra e regressão](docs/agents/S28L_FIPE_MY.md).

- 28K · 23/12/2026 · QA · MSRP

A primeira observação oficial verificável define o início efetivo do preço sem data inicial declarada. A referência LAST_KNOWN continua acessível após o vencimento e o Price Agent mantém a busca por atualização. [Validação e limites](docs/agents/S28K_MSRP.md).

- 28K · 23/12/2026 · QA · Os T1 receberam 66 Specs e dois preços para revisão. T5 permanece sem FIPE ou MY comprovado. [Evidência, jobs e limites](docs/agents/S28K_MULTI_SOURCE.md).

- 28K · 23/12/2026 · QA · A FIPE confirmada com referência e versão exatas resolve MY no próximo ciclo livre do Planner. Arcfox T1 PRO e MAX avançaram para MY 2027. T5 MAX aguarda evidência oficial. [Recibos e regressão](docs/agents/S28K_FIPE_MY.md).

- 28J · 22/12/2026 · QA · Brand e MY compartilham o Budget Control na revisão 680. BAIC preparada e desligada. [Resultados, limitações e piloto](docs/agents/S28J_BRAND_MY.md).

- 28I · 22/12/2026 · QA · A revisão 665 preserva o Gate ao editar marcas. MMV, Spec e Price herdam o teto por job na seção Orçamento. A admissão exibe o motivo por marca para Spec e Price. Homologação paga pendente por falta de ambiguidade elegível.

- 28I · 22/12/2026 · QA · O worker aplicou 136 Specs adicionais nos Niro e integrou candidatos de Spec e Price ao Budget Control. Política 657 preservada, sem gasto novo. [Auditoria e jobs](docs/agents/S28I_ENRICHMENT.md).

- 28H · 22/12/2026 · QA · Reavaliação horária do catálogo no worker, aplicação parcial de Specs e registro de MSRP por versão e vigência. [Resultados](docs/agents/S28H_HOURLY.md).

- 28G · 21/12/2026 · QA · Revisões promove o vínculo FIPE candidato e separa a Rio Limited da SX Prestige no replanejamento. [Validação](docs/agents/S28G_FIPE_REVIEW.md).

- 28G · 20/12/2026 · QA: handoff semântico e replanejamento incremental na fila
  existente. Cinco jobs reais Kia concluídos até FIPE por dois MMVs, três
  candidatos em revisão; MMVs/produtos preservados. Bootstrap pela ativação
  atual, correção de preflight e retomada limitada do mesmo job. Reinício sem
  duplicação; 97 testes focados e SQL rollback aprovados. Custo novo US$0,
  política 650 e quatro UNKNOWN/US$0,011152 preservadas. MY/Spec/Price OFF.
  Falhas globais, IDs, commits e deployments no relatório
  docs/agents/S28G_SEMANTIC_KIA_RESULTS.md.

- 28 · 15/12/2026 · MMV Discovery usa credencial dedicada e recupera o recibo sem novo envio. Urban em UNKNOWN. Tera manual elegível sob Gate do PO. [ADR e evidências](docs/agents/S28_MMV_RECOVERY_ADR.md).

- 28 · 15/12/2026 · QA · Flight Control com teto por job, revisão de conflitos MMV e liquidação por recibo. Gate OFF na revisão 634. Piloto pago pendente de ativação pelo PO. [ADR](docs/agents/S28_FINANCE_ADR.md).

- 28F · 14/12/2026 · Nove vínculos Volkswagen confirmados pela FIPE oficial e nove MYs aplicados. 32 jobs concluídos, 1.129 Specs e cinco preços reutilizados. Os quatro Nivus seguem sem preço público comprovado. QA pausado na revisão 599. [Resultados e IDs](docs/agents/S28F_CONTINUIDADE.md).

- 28F · Volkswagen Brasil · 14/12/2026 · Escopo único VW e Volkswagen. Onze jobs concluídos e nove MMVs privados vinculados. Nove códigos FIPE aguardam revisão antes de MY, Spec e Price. QA pausado na revisão 540. [ADR e resultados](docs/agents/S28F_ADR.md).

- 28E · 14/12/2026 · Nove frequências em QA. Restart SUPERVISED com Gate OFF comprovado para a confirmação do run Ford. Revisão 449 pausada. Piloto Volkswagen inativo, com identificação VW e MMVs pendentes. [Relatório](docs/agents/S28E_RESTART.md).

- Sprint 28E · 14/12/2026 · QA com agenda dos oito agentes, Auto run, retomada FIPE, drawer lateral e vigência automática. Seis jobs Ford concluídos, produtos 1288 e 1289 e dois preços em revisão. Revisão 292 pausada, Gate OFF. Ver [ADR 28E](docs/agents/S28E_ADR.md).

- Sprint 28D: verified automatic Ford MY, official PDF scope binding and deterministic Spec extraction; fix Ford materialization, MY-specific FIPE blocks and frozen Price source isolation. Audit in existing cases/jobs/runs; no human approval fabricated. QA completed: 9 Spec + 1 Price, 127 Specs, nine private MY/products, Ranger XLS price R$309600 pending review. Cost0; final DISABLED/paused/FordOFF/GateOFF revision258.

# Changelog

- Sprint28D — Brand→MMV por conteúdo oficial: recibos classificados, reutilização
  canônica e aplicação automática vinculada a job/run/snapshot, sem aprovação
  humana fabricada ou confirmação por URL. Ambiguidades e mudanças sensíveis
  continuam em Revisões. Dispatcher/fila existentes, zero inferência paga.
  Adaptador isolado em subpath de servidor para preservar o middleware Edge.
  QA:21 jobs concluídos (Brand1/MMV1/FIPE10/MY9),10 identidades novas,6
  reutilizadas,17 findings e9 propostas MY. Sem inferência, voto humano ou
  reserva nova; final revisão184 DISABLED/pausada/FordOFF/GateOFF.
  Corrigida separadamente a projeção Web que ocultava conflitos oficiais
  diante de propostas históricas. Evidências e limitações no relatório28D.

- Sprint28D: corrige RegExp Unicode que fazia todas as fontes HTML falharem
  como 599; persiste recibos de transporte/snapshot no job compartilhado.
  Corrige admissao do replay Brand deterministico existente, validando parent
  concluido no mesmo escopo, sem habilitar inferencia ou ampliar limites.
  Admissao NULL agora falha fechada. Corrige rotas Ford migradas e3 redirects;
  QA85e88fb7-2081-45e2-b426-d0f74fb0a624.3 jobs reais,5 HTML recuperados,
  13 paginas verificadas e2 findings,sem inferencia/reserva/canonico novo.
  Final revisao164 DISABLED/pausada,GateOFF.

- Sprint28B: recuperação canônica reutiliza o mesmo job/run raster persistido,
  sem novo fetch, extração ou provedor. Corrige lock financeiro redundante que
  falhava com SQLSTATE42501 sob service_role; preserva os privilégios financeiros
  e o erro histórico. Testes de transação agora incluem o papel real do Worker.

- Sprint28B — extração raster Jeep: leitura conferida por regiões dos dois PDFs
  exatos e replay do contrato de trechos da Sprint27. Novo trabalho distingue
  revisão de extração de aplicabilidade, reutiliza os oito findings e reconcilia
  somente destinos existentes com tipo/unidade/opção comprovados. Nenhum Spec
  global ou alias é criado automaticamente; conflitos continuam em Revisões.

- Sprint28B — ajuste do PO: agentes classificam aplicabilidade de fonte com
  conteúdo/hash, origem qualificada, MMV/MVS/powertrain e MY; apenas incertezas
  exigem Revisões. Duas fontes Compass vinculadas automaticamente, com auditoria
  sem voto humano. Corrigida a guarda do materializador Spec; dois jobs reais
  concluídos, oito findings de extração, custo US$0 e autopausa comprovada.

- Sprint28B: fontes oficiais Compass1240/1241 vinculadas por MMV/MY na revisão
  existente. Spec determinístico integrado ao lote/dispatcher, com hashes,
  dependência de aprovação real, findings, bundle e Catalog Completion parcial.
  Revisões Price/Spec isoladas; nenhuma chamada paga ou aprovação pelo agente.

- Sprint28B: Price concluiu os dois Compass MY2027 em QA, gerando NEW_PRICE
  R$278.990/R$233.990 sem provedor ou novas reservas; recuperação preserva jobs
  e falhas SETUP, replanejamento e autopausa comprovados. Recuperadas fontes
  técnicas oficiais; corrigidos aliases FIPE de chassi/transmissão com testes.
  Spec/Ford preservam revisões obrigatórias. Reservas Kia UNKNOWN intocadas.

- Sprint 28B: Price source-first integra o lote determinístico e a fila existentes,
  com alvo/hash/preço congelados e envelope zero provedor. Divergências são
  recusadas antes da gravação; bundle e reavaliação preservados no job.

- Sprint 28B: decisões MY reais do operador aplicaram dois MY2027/produtos;
  o Worker detecta recibos humanos no claim existente e replaneja dependências.
  Duplicidade não reaplica catálogo; rejeição não aplica; bloqueios de MY ficam
  restritos ao ano afetado. Sem novas filas/controles e sem liberação financeira.

- Sprint 28B: cinco jobs MY concluídos em QA sem provedor: duas propostas MY2027
  e três incertezas. Recuperada falha real de permissão de contexto preservando
  os mesmos jobs e sua auditoria; lote encerrado e pausa restaurada. Spec/Price
  reavaliados e bloqueados pela revisão MY. Price e reservas UNKNOWN intactos.

- Sprint 28B: lote FIPE existente admite MY por evidências MMV, usando a mesma
  fila e os oito switches. Propostas e incertezas seguem para Revisões, sem
  pesquisa paga ou aplicação automática; resultados e reavaliação de Spec/Price
  ficam auditáveis no job. Reservas UNKNOWN do Price permanecem preservadas.

- Sprint 28B: SX executado em QA com HTTP 200 após remoção de
  `prompt_cache_retention`; run, recibo e finding NEW_PRICE de R$ 219.990,00
  persistidos para revisão. Lote encerrado automaticamente, Gate OFF e pausa
  restaurada. Três reservas UNKNOWN preservadas (US$ 0,009131).
- Sprint 28B: Worker encaminha MY com parentRunId para reutilização MMV sem
  IA, sem fallback pago; filtro de MMV canônico preservado no processamento.
  Nenhuma liberação adicional de agentes pagos ou nova fila.

- Sprint 28B: chamadas pelo transporte compartilhado fora de um contexto de
  Worker também emitem diagnóstico seguro de runtime, sem prompts ou bodies.

- Sprint 28B: execução única SX retornou HTTP 400 no parâmetro de retenção de
  cache; diagnóstico persistido, lote fechado e Gate OFF. Novos requests Price
  omitem o campo legado incompatível. Nenhum replay ou terceira geração;
  reservas EX/SX UNKNOWN preservadas.

- Sprint 28B: diagnóstico no transporte compartilhado, recibo seguro e bundle
  de recuperação no job existente; autorizador de lote aceita um único SX,
  preservando budgets, hashes, exclusividade e pausa automática. Leitura de
  diagnósticos no Flight Control acompanha o Web QA em branch própria.

- Sprint 28B: diagnóstico do primeiro Price pago; metadados seguros de etapa,
  HTTP, IDs, envio e persistência nos logs e no erro do job. Diferencia falhas
  do contador, transporte, parsing e gravação, preservando UNKNOWN e bloqueios
  de repetição. Correção local, testes com SDK simulado no transporte e teste
  PostgreSQL QA em rollback; sem deploy, nova geração paga ou mudança em Produção.

- Sprint 28A: transporte OpenAI QA condicionado à política persistida
  e ao registro de autorização por envio, em implementação local.

- Sprint 28A: três migrações instaladas em uma transação no Supabase QA,
  com revisão inicial desabilitada, postflight e histórico verificado.

- Sprint 28A.6: ordem de migrações, roteiro de homologação e validação
  do contrato financeiro em transações revertidas no QA.

- Sprint 28A.5: preflight do marco financeiro QA, permissão de um job
  Price e pausa auditável sem corte ou ativação automática.

- Sprint 28A.4: contagem oficial no adaptador compacto e ligação opt-in
  à admissão e autorização transacional em QA.

- Sprint 28A.3: envelope textual do Price compacto e contrato local de
  revisões de política e autorização de tentativa em QA.

- Sprint 28A.2: bloqueio de envelopes sem teto demonstrável e registro
  local de evidência de overage no contrato de admissão QA.

- Sprint 28A: contrato QA opt-in de admissão financeira diária/mensal,
  integração local do coletor e contrato do futuro planner.

- Sprint 27: piloto local de replay de regras de extração de specs com
  evidência atual e propostas supervisionadas para PDF e configurador.
- Sprint 27: integração local do aprendizado na revisão de specs, com
  prévia do replay e migração de regras supervisionadas para QA.

## 2026-12-07 - Independent height verification in Spec Inbox

PDF vehicle height stays in the audit payload until an independently checked
excerpt confirms the millimetre value. Catalog hints distinguish internal
mirrors, measured wheel diameter and built-in GPS. Unspecified charger options
remain pending.

## 2026-12-07 - Spec Inbox multi-source review with confirmed aliases

Document-only validation preserves distinct findings that share a label and
reports prior alias matches separately. Configurator review verifies the
equipment response before using a trim-specific link when the browser retained
the original page URL.

## 2026-12-07 - Bootsy semantic equipment equivalences

Document and configurator previews recognize complete equipment names and
their explanatory acronyms without requiring learned aliases. Incompatible
types, units, values and conflicting aliases stay subject to review.

## 2026-12-07 - Verified configurator alias review

QA permits operator learning for the exact Hill Start Assist equivalence
to `SF_0023` when the official standard-equipment evidence matches. Document
learning and ambiguity, type, unit and conflict checks remain in force.

## 2026-12-07 - QA Spec operator source routing

The operator review RPC recognizes verified PDF validations and configurator
findings through their original provenance. Configurator links require the
observed standard item and its exact typed canonical option. Document alias
learning and the operator decision ledger remain in the existing transaction.

## 2026-12-07 - Spec Inbox configurator review in QA

The existing QA worker can stage typed configurator proposals from a verified
capture and linked PDF runs. Equivalent earlier findings are skipped and
package-dependent evidence is retained separately in the run summary.

## 2026-12-07 - Spec Inbox configurator dry-run

The Spec Inbox preview reads the Browser Worker full-capture contract and the
document extraction for one verified product. It keeps source evidence and
package conditions, reports typed catalog suggestions and proposes only
reviewable aliases. The preview makes no canonical writes.

## 2026-12-07 - Spec review of compound powertrain claims

Document matching uses explicitly reported transmission technology, gear
count, turbo and fuel to suggest individual catalog options for review.
PDF extraction requests separate typed claims for those source facts.

## 2026-12-07 - Sprint 27 Spec Inbox source validation

The Spec Inbox can validate an existing QA extraction against verified source
excerpts and publish only changed review proposals. PDF extraction now directs
attention to small technical figures and standard equipment. Canonical hints
cover common dimension, trunk, power and torque labels and require explicit
driven-axle evidence for traction codes.

## 2026-12-07 - Sprint 27 Spec Inbox version evidence

Spec PDF extraction recognizes commercial labels with a model-year suffix when
the document prints the version and the matching model year separately. QA
worker diagnostics retain stable Spec Inbox and PDF validation codes.

## 2026-10-26 - Sprint 24B.4A atomic intelligence persistence

Added a local additive SQL draft for immutable intelligence units, receipts,
candidate snapshots and append-only human reviews. New commit/review/query RPCs
reuse 24A leases/fencing and candidate identities with atomic rollback, semantic
idempotency, revision/pointer guards and human-review CAS. Complete bounded source
journals prevent partial projections; concurrent legacy identity changes abort.
Core and the existing injected Supabase adapter expose the versioned protocol;
the operational QA allowlist remains closed to the new RPCs. Extended the existing
disposable PostgreSQL harness with real concurrency, rollback and crash tests.
Original migrations/manifest, RSS checkpoints and commercial tables are preserved.
Validation, SQL inventory/hash, limits, rollback and the authorization-gated QA
preflight are recorded in docs/agents/WATCHER_ATOMIC_INTELLIGENCE_24B4A.md.
Local validation: 436 Watcher tests and 49 PostgreSQL 17.6 scenario groups PASS;
typecheck/build and scoped lint/format/diff PASS. Global debt remains: 51 Web lint
warnings, 777 formatting files and six known functional failures. Commercial
5-second timeouts disappear in the explicit 30-second serial diagnostic, which
has 1300 passing tests and only those six failures; default global checks still fail.
No remote migration, real-article analysis, production operation or activation.

## 2026-10-26 - Sprint 24B local intelligence and candidate foundations

Added pure, bounded Watcher interpretation of stored revisions using reviewed brand
aliases and canonical MMV snapshots. Versioned literal evidence, conservative BR/claim
rules, seven event categories, ABSTAIN, deterministic candidate correlation, revision
history/replay, evidence quality and optimistic review remain separate from catalog apply.
Added an incremental local journal and disabled AI admission plan reusing existing cost
policy and usage types, without provider/HTTP/Supabase or paid execution capability.
51 new tests pass (400 targeted Watcher tests in total); typecheck/build and Core lint
pass. Known global Web lint/Core failures and formatting debt remain documented.
Final serialized Core: 1284 passes, the six baseline failures and no timeouts.
No remote reprocessing, migration, production/Legacy change, commit/push or deployment.
24B.4 is gated on an approved transactional persistence design; the twenty real QA
articles are not yet evaluated. Architecture, coverage and controlled read-only QA plan
are in docs/agents/WATCHER_INTELLIGENCE_24B.md and WATCHER_QA_INTELLIGENCE_24B.md.

## 2026-10-26 - Sprint 24A final commit consolidation

Consolidated the reviewed Watcher entrypoint, deterministic tests and QA postflight/
pilot reports for publication exclusively on sprint-24-watcher-local. Final checks:
349 targeted tests, typecheck/build, changed-file lint/format and diff checks pass.
Global lint/format retain 51 Web warnings and 780 files; serialized Core reproduces
the six known baseline failures (1233 passes), without the four timeouts seen in
the concurrent global run. No new functional regression identified; protected SQL,
manifest, Core/Web, production configuration and Legacy remain unchanged.
No new collection, remote data operation, AI, migration, history repair or deploy.

## 2026-10-26 - Sprint 24A.5B reviewed entrypoint and first live QA pilot

Removed the CLI's separate live validation fetch: the existing ingestion pipeline
now validates and processes the single authorized RSS response. Strengthened source
and checkpoint comparison, added timeout/persistence/duplicate/checkpoint failure
tests and sanitized HTTP/failure evidence. Existing QA guards and SQL are unchanged.
One Motor1 request returned HTTP 200 and 20 valid items. A single COMMITTED batch
(9579c635-4397-44f2-8050-a3ce12bcdbc0) persisted 20 articles, feed items and initial
revisions in QA. Independent RPC readback confirmed all links, checkpoint and released
lease. No rejects, duplicates, AI, production access, second cycle or deployment.
349 targeted tests and global typecheck/build pass. Global Web lint, eight Core test
failures and formatting debt remain outside Watcher. Report and ten literal title
samples: docs/agents/WATCHER_QA_PILOT_24A5.md. No commit or push; pilot closed.

## 2026-10-26 - Sprint 24A.5 single-pilot entrypoint preparation

The requested real collection was stopped before RSS/network or remote writes because
no manual collection/persistence entrypoint existed. Prepared a minimal CLI/glue over
existing Watcher components, with read-only feed validation, one ingestion fetch/one
persist attempt, exclusive local attempt journal and readback-only reconciliation.
Exposed existing parser format/count telemetry for accurate metrics and added mock
tests. This is preparation only: no real batch, collection, AI, schema/permission change,
Legacy change, deployment, commit or push. See WATCHER_QA_PILOT_24A5.md for the FAIL
result and NO-GO recommendation for 24B pending the first actual QA batch.
346 targeted tests, global typecheck/build and scoped lint/format pass; broader Web
lint, six Core failures and formatting debt in 780 files remain outside this change.

## 2026-10-26 - Sprint 24A.4 HTTPS postflight and runtime validation

Validated the deployed QA Watcher over HTTPS only: ten empty tables, watcher_query
and adapter reads, plus eight RPC signatures via OpenAPI; all 19 requests returned 200.
Added twelve deterministic runtime contract tests; 334 targeted tests and global
typecheck/build pass, with scoped lint/format passing. Global Web/Core/format debt is
reported separately. GO for a single manual QA pilot awaits specific authorization.
Documented
the supplied remote versions, metadata-only reconciliation proposal and a one-source
manual pilot plan in docs/agents/WATCHER_QA_POSTFLIGHT_24A4.md. No runtime, migration,
RLS/grant or remote data changes; no collection, OpenAI, deploy, Legacy change, commit or push.

## 2026-10-26 - Watcher operations through Supabase APIs

Consolidation records owner-supplied QA baseline evidence: PostgreSQL 17.6, no Watcher
tables and neither approved migration registered. No migration application is included.
Consolidation rerun: 76 targeted tests and global typecheck/build pass; approved migration
hashes match HEAD. Broader gates remain failing in Web lint, eight Core tests and
formatting in 782 files; no unrelated Core/formatting changes are included.

Runtime now uses the standard Staging SUPABASE_URL/SUPABASE_SERVER_KEY with the
existing HTTPS RPC adapter and mandatory QA guard. The approved-file loader no longer
requires a PostgreSQL password or constructs WATCHER_QA_SQL_URL. SQL connection aliases
remain rejected. Added a read-only Management API adapter and preflight CLI, with
separate token authentication, fixed QA endpoints, redirects/timeouts and fail-closed
catalog/history validation. The offline plan prepares ordered administrative migration
descriptors with pinned hashes; no migration application capability or command is enabled.
SQL functions, transactions, migration bytes and manifest are unchanged.
56 targeted tests, global typecheck/build and scoped lint/format pass. Remote API
preflight is blocked before HTTP because the Management token is absent; global
Web lint, six Core tests and broad formatting debt remain outside this change.
See ADR-022 and docs/agents/WATCHER_QA_API_DEPLOYMENT.md for deployment review and risks.

## 2026-10-26 - Watcher migration LF normalization

Added an explicit text/eol=lf rule for supabase/migrations/*.sql and normalized only
the two approved Watcher SQL files from CRLF to LF. Both approved SHA-256 hashes
match unchanged; SQL semantics, manifest and QA guards are preserved. Offline QA
plan, 46 targeted safety/configuration tests and git diff --check pass.
No database connection, migration execution, collection, deployment, commit or push.

## 2026-10-26 - Watcher QA approved password loader

The offline CLI reads only the approved staging secret file, verifies its QA identity,
and constructs the direct TLS PostgreSQL URI in memory from SUPABASE_POSTGRES_PASSWORD.
Special characters are encoded; conflicting process configuration is rejected.
No connection, migration execution or credential persistence is introduced.

## 2026-10-25 - Sprint 24A.3b-Fix QA safety and readiness

Implemented mandatory QA-only target/configuration guards, guarded operational executor,
exact HTTP request URL preservation, explicit migration function ACLs, SHA-256 allowlist,
offline deployment plan and catalog-only read-only pre/postflight artifacts. No remote
connector is bundled in the CLI. 306 targeted tests and 23 disposable PostgreSQL scenario
groups pass; global baseline debt is preserved. See [QA safety report](docs/agents/WATCHER_QA_SAFETY_24A_3B_FIX.md).
Zero remote Supabase connections/writes, feed collection, OpenAI, deploy, Legacy changes,
commits or push. 24A.3b-2 remains unstarted pending approval and reviewed read-only preflight.

## 2026-10-25 - Sprint 24A.3a Watcher persistence foundation

Local-only PostgreSQL schema (seven operational tables plus revisions, batch receipts and
observation journal), pure Core repository port and injected Supabase RPC adapter implemented.
Atomic leased commits, fencing, replay receipts, revision history, source/candidate snapshots,
RLS and minimal grants are covered by 262 targeted TypeScript tests and 21 disposable PostgreSQL
scenario groups. No remote migration or operational integration was enabled. Full validation,
baseline failures and residual risks: [Watcher 24A.3a](docs/agents/WATCHER_PERSISTENCE_24A_3A.md).
Zero remote writes, feed collection, AI, UX, deploy, Legacy changes, commits or push.
Sprint 24A.3b is not started; remote activation awaits review.

## 2026-10-25 - Sprint 24A.2 RSS/Atom ingestion

Local opt-in RSS/Atom parsing, pinned HTTPS transport and incremental in-memory processing
implemented; no real feeds fetched. Fixed sax/ipaddr.js dependencies and injected offline
network tests cover XML/DTD limits, SSRF, compression, timeout, conditional requests and replay.
History/current state preserve revisions and origins; failures/truncation freeze checkpoints.
226 targeted tests pass (119 Core + 107 scripts), including all 109 from 24A.1. Global baseline
failures and six separately reproduced legacy script-test failures are documented in
[Watcher 24A.2](docs/agents/WATCHER_INGESTION_24A_2.md).
No remote writes, AI, migrations, deploy, UX, operational Brand Connector integration or commits.
Sprint 24A.3 is not started.

## 2026-10-25 - Sprint 24A.1 Watcher foundation hardening

Local deterministic Watcher hardening and pure incremental ingestion contracts implemented.
Editorial market is separate from Brazil applicability; GUID identity is source-scoped with
canonical URL fallback. Versioned SHA-256 evidence, bounded runtime validators, strict dates,
normalized URL errors and deterministic representatives are covered by 109 targeted tests.
No other agent contracts, dependencies, database, migration, remote writes, deploy or UX changes.
Sprint 24A.2 is not started. Global gate limitations and baseline reproduction are recorded in
[Watcher 24A.1](docs/agents/WATCHER_FOUNDATION_24A_1.md).

## 2026-10-25 — Sprint 23 production promotion completed

Production runtime is pinned to `0ea47383d94be55f4273c48ff3687126eaa285a2` on `release/sprint-23-production-2026-10-25`; Railway deployment `fabe508e-9f1d-42e2-8650-1ef3caafc871` reached SUCCESS. Production URL: https://compra-carweb-production.up.railway.app . Nine allowlisted schema migrations applied; existing owner explicitly registered as Master; no QA data copied, no agent worker/scheduler enabled and no secrets rotated. All five production business-data counts/fingerprints remained identical before/after. Public home, 60 model cards, MMVY/spec comparison, unique advantage checks, radar for currently priced models, protected admin redirect and /api/health were verified. Corporate price-list access and public signup/SMTP remain known scope limitations; authenticated owner browser verification is the first real session. Details and rollback baseline are recorded in docs/releases/2026-10-25-sprint-23-production.md.

## 2026-10-25 — Sprint 23 production release preparation

Owner authorized promoting the QA application to production, without copying QA data. Release allowlist contains seven UX/access/pricing migrations and two QA-validated security hardening migrations. Existing verified owner receives an explicit Master grant; pending accounts remain unchanged. Agent workers, schedulers and QA-only migrations remain in QA. Production data fingerprints and rollback baseline are recorded in docs/releases/2026-10-25-sprint-23-production.md. Main and QA histories diverged; the release must record both parents and promote the accepted QA implementation rather than force-reset main.

## 2026-10-25 — MMVY comparison column headers

QA: specification comparison column headers now show brand/model and version plus the full model year (e.g. BYD Atto 2 GL 1.5 PHEV DHT 2027). Removed production year, abbreviated PY/MY pairs and separator dots from their visible label and accessible tooltip. The version/year line wraps without truncating the model year. The shared header applies to desktop, mobile and the synchronized fixed header.

## 2026-10-25 — Comparison ties and cleaner mobile drawer

QA: orange checks now require exactly one winner per row. Equal equipment presence and tied best numeric values (including a tie among a subset of the compared models) receive no orange checks. Unique advantages remain highlighted. Removed the mobile drawer X and its unused CSS; outside-tap, Escape, destination selection and route/breakpoint closure remain available. Seven winner regression tests added to the QA release gate.

## 2026-10-25 — Sprint 23D QA UX follow-up

QA only: fixed viewport mobile navigation via body portal, hidden logo trigger when open, subtle brand border, account navigation layout, collapse-on-navigation and disabled News/Chat. Unified technical-sheet top spacing; added specification editor return action. Comparisons now scroll vertically with the document, pin only the model-name header at the top, and support mouse dragging plus native touch horizontally. Mobile price sort controls have equal padding and aligned official icons. Operational status filters replace obsolete workflow options; future and expired prices remain separate. Brand batch loading gives explicit feedback. Policy history mounts details only when expanded. Display text selection disabled, editable fields exempt; this is not copy protection.

Validation: browser fixtures at 320/393/768/1440px confirmed mouse drag, model header pinning, vertical touch, fixed menu position on long policies, hidden duplicate logo, disabled News/Chat, exact sort/disclosure alignment and empty-brand feedback. No live data mutations. Full check results recorded in docs/admin/SPRINT_23D_MOBILE_NAVIGATION.md.

## Sprint 23D — responsive comparisons and price details (2026-10-24)

- Align specification comparison padding with the model comparison and stretch mode/export controls across the mobile content width. Restore vertical page scroll chaining while retaining horizontal table scrolling and desktop behavior.
- Replace mobile price tables with MMVY disclosure rows showing price, validity, status, update date and the existing management actions; keep desktop tables. Stack price filters into usable mobile rows.
- Share immediate, deterministic client sorting across both price lists with ascending → descending → default cycling, numeric prices, natural vehicle names and open-ended dates last. Management sort URLs use native History without refetching the already complete dataset.
- Replace both floating menu glyphs with the existing official four-squircle brand asset inside the same flat graphite circle. No new dependencies, schema, data, permissions or credentials. QA only.

## Sprint 23D — mobile navigation pilot (2026-10-24)

- Reuse the desktop sidebar content and tier-specific links inside a mobile modal drawer, replacing the old public/admin topbars below 1024 px.
- Add the approved Figma mobile menu SVG in a flat 64 px graphite button; slide the panel and button over 300 ms, with a fading backdrop and reduced-motion support.
- Close on outside tap, Escape, navigation and desktop resize; trap focus with native dialog, lock background scrolling, preserve safe areas and reserve bottom page space.
- Keep existing server authorization, desktop navigation, database state and credentials unchanged. Publication scope: Compra Car QA only.

## Sprint 20F.1 — discovery persistence and safe diagnostics (2026-10-02)

- Current MMV discovery aggregates body/model proposals by normalized model, body and proposed model before Agent Platform mapping, merging distinct evidence and removing repeated observations with the existing evidence helper. POSSIBLE_BODY_SPLIT remains review-only.
- Brand Connector prompt now explicitly requires same-response evidence on each candidate domain or a DNS subdomain, proving official ownership; unsupported domains belong only in warnings. Domain validation is unchanged.
- Brand Connector transport errors now expose typed safe BAD_REQUEST/AUTH/RATE_LIMIT/TIMEOUT/CONNECTION/SERVER_ERROR/FAILED codes, preserved by CLI allowlisting, without raw SDK data or cause. No retry added.
- No live research, remote persistence, review, activation, MMV apply or Production change performed.

## Sprint 20E.1 — canonical MMV registry / Option A (2026-10-01)

- Option A implemented: year-independent `catalog_mmvs` is now the canonical MMV bank, while `products` remains the MMVY occurrence table.
- Staging-only migration `20261001184015_sprint_20e_canonical_mmv_registry` creates the server-only MMV registry, nullable `products.mmv_id`, indexes and transactional `apply_catalog_mmvs` RPC.
- Migration is additive: zero backfill, zero existing Product mutation, nullable relationship and ON DELETE RESTRICT.
- Apply RPC rechecks COMPLETED MMV_DISCOVERY run, latest ACCEPT review, exact proposal/fingerprint, allowed reason class, market, identity shape and newer-finding staleness under the same advisory lock used by reviews.
- Staging transactional smoke validated apply, idempotent reapply and stale-proposal rejection; smoke rows were rolled back. Registry remains empty and no Product is linked.
- Core/adapter/Admin now expose canonical MMV read/apply contracts. NEW_MODEL findings may stage multiple resolved MMVs atomically; Apply remains separate from review and never creates Product/PY/MY.
- Production was read-only audited and remains unchanged. Production migration history contains two 2026-09-29 entries absent from this Git branch/Staging; production migration promotion is blocked until history is reconciled.
- No QA/Staging data will be copied to Production.

## Sprint 20E — Review / Apply contract (2026-10-01)

- Added explicit separation between discovery finding, human review and canonical apply.
- Directly stageable MMV classes are NEW_MODEL, NEW_COMMERCIAL_VARIANT and SAME_LABEL_DISTINCT_POWERTRAIN; rename/body/successor/discontinuation/package/ambiguity remain review-only.
- Applicable findings now carry `STAGE_MMV_IDENTITY` proposals and are gated by COMPLETED run, latest ACCEPT review, supported reason class, proposal presence and current fingerprint.
- Added stale-proposal protection and an explicit core block preventing Sprint 20 from creating year-aware `products` rows without PY/MY.
- Documented the remaining architecture decision: dedicated canonical MMV registry vs keeping accepted MMVs only in Agent Platform until Sprint 21. Recommendation: dedicated MMV registry.
- No migration or remote mutation performed.

## Sprint 20D — Evidence & Confidence (2026-10-01)

- Added source authority semantics for MANUFACTURER, FIPE and SECONDARY evidence.
- Added corroboration levels from single-primary through cross-primary manufacturer + FIPE support.
- Added LOW/MEDIUM/HIGH evidence readiness, explicitly separated from provider extraction confidence and from novelty probability.
- Conflicting/insufficient evidence caps readiness at LOW; high-risk rename/body/successor/discontinuation/ambiguity classes cannot reach HIGH in 20D.
- Every 20D assessment remains VALIDATION-only with `automationEligible=false`; no readiness level authorizes catalog mutation.
- Manufacturer discovery evidence is internally tagged as MANUFACTURER; evidence fingerprints advanced to v2 and include source provenance.
- Agent Platform persists `evidenceAssessment` in existing payload JSONB; Admin surfaces readiness, corroboration and explicit human-validation status.
- MMV reconciliation schema advanced to `20D.1`. No migration or Production write.

## Sprint 20C.2 — validation hardening (2026-10-01)

- Fixed numbered transmission normalization so `AT6`/`MT6` resolve to AT/MT families instead of creating matcher uncertainty.
- Descriptor-only transmission naming now reconciles to the existing MMV rather than producing a false new-version proposal.
- Fixed MMV platform mapper typing by making matched observations explicitly carry `reasonCode: null`.
- Updated captured Jeep regression to expect reconciliation schema `20C.2`.
- Removed an accidental REJECT redirect from the Admin review action; ACCEPT/REJECT/DEFER now consistently remain append-only review actions and return success state without navigation side effects.
- Sprint 10C timeout failures remain unrelated baseline behavior.

## Sprint 20C.1 — Agent Platform reason codes & body review (2026-10-01)

- Fixed candidate validation so only new `bodyStyle` may be omitted; legacy required fields such as `trim` remain strict.
- Reconciliation output advanced to `20C.2` because findings now carry deterministic MMV reason codes and body-model proposals.
- `NEW_VERSION` findings now persist proposal reason classes such as `NEW_COMMERCIAL_VARIANT`, `DESCRIPTOR_ONLY_VARIATION`, `SAME_LABEL_DISTINCT_POWERTRAIN` and `POSSIBLE_RENAME`.
- Body split proposals are persisted as review-required `AMBIGUOUS_MMV` findings with structured proposal + evidence; Accept still performs no canonical mutation.
- Admin queue/detail surfaces the reason code to the operator.
- No migration or Production write.

## Sprint 20C — body intelligence & reason classification (2026-10-01)

- Product research schema v3 now captures explicit nullable `bodyStyle` without allowing the provider to rewrite the model name.
- Current discovery snapshot advanced to `20C.1` and emits review-only `POSSIBLE_BODY_SPLIT` proposals such as `A3 + Sedan -> A3 Sedan`.
- Added deterministic MMV change reasons for `SAME_LABEL_DISTINCT_POWERTRAIN`, `NEW_COMMERCIAL_VARIANT`, `DESCRIPTOR_ONLY_VARIATION` and `POSSIBLE_RENAME`.
- Kept transmission, drivetrain and engine-label wording non-identifying by default; all new body/version classifications remain review-required.
- Added body-aware discovery identity and strict OpenAI v3 fixtures; historical core fixtures remain compatible through null normalization.
- No migration, canonical catalog mutation, provider call or Production write.

## Sprint 20B.1 — discovery snapshot compatibility fix (2026-10-01)

- Preserved validated pre-dedup observations alongside deduplicated current candidates in `CurrentMmvDiscoverySnapshot`.
- Legacy model-level aggregation now consumes validated observations, restoring the pre-20B confidence/evidence semantics without re-coupling discovery to the legacy catalog.
- Corrected Brand Connector fixture coverage to use the exact allowed official host.
- Added regression coverage proving observations remain distinct while current candidates deduplicate.
- No schema, migration or remote data change.

## Sprint 20C — MMV identity foundation (2026-10-01)

- Added deterministic current-discovery MMV identity projection that preserves official version labels while distinguishing same-label commercial variants through explicit powertrain/propulsion/displacement evidence.
- Kept engine label, transmission and drivetrain non-identifying by default to avoid false MMVs from technical descriptors such as AT vs AT6.
- Added tests for Commander-style same-label/different-powertrain identity, descriptor-only variations, trim fallback and unresolved model-only observations.
- No legacy catalog rewrite, migration or canonical apply behavior introduced.

## Sprint 20B — Current MMV Discovery Engine (2026-10-01)

- Separated current-market discovery from legacy reconciliation through `CurrentMmvDiscoveryAgent` and immutable `CurrentMmvDiscoverySnapshot/20B.1`.
- Current discovery now resolves Brand Connector, validates/filters official evidence and deduplicates candidates without any legacy catalog dependency.
- Existing `NewProductCheckAgent` now reconciles from the current snapshot, preserving historical 19A.4 outputs and matcher behavior.
- Added `--discovery-only` CLI mode plus `agent:mmv-discovery:dry-run`; discovery-only reports are stored separately and cannot persist reconciliation findings.
- Added targeted FIPE lookup boundary as a separate source contract; no undocumented bulk FIPE enumeration.
- No migration, provider call, Staging write or Production mutation in implementation.

## Sprint 20A — MMV Discovery contract & audit (2026-10-01)

- Sprint 20 opened on `sprint-20-mmv-discovery-agent`, based on validated Sprint 19C agent stack.
- Frozen MMV business contract: commercial version changes create reviewable new-MMV candidates; packages do not; named special editions do; body derivatives may resolve into distinct models; facelift with same model remains same model; fuzzy matching only proposes.
- FIPE promoted to first-class independent BR discovery/corroboration source, separate from manufacturer Brand Connector domains.
- Lifecycle fixed to preserve history and raise possible deactivation only after approximately 7–10 consecutive missing runs; no automatic deletion.
- Audit found two mandatory architecture gaps: legacy canonical MMV grouping by brand+model+version cannot represent same visible label with distinct powertrains, and current source contract is manufacturer-only.
- Added `docs/agents/MMV_DISCOVERY_AGENT_20.md` and pure core contract types for source kinds, decision maturity, reason codes, body observations and internal commercial-variant discriminator.
- No migration, remote database write, provider call or Production mutation in 20A.

## Sprint 19C — fechamento real end-to-end

- **COMPLETE / REAL CROSS-BRAND ONBOARDING VALIDATED**: operador confirmou discovery,
  review e ativação VW/BR ACTIVE v1 e MMV real COMPLETED em aproximadamente 4m12s.
- 25 findings persistidos, 64/64 evidências nos domínios permitidos e catálogo canônico
  preservado; métricas e runs no [relatório final](docs/agents/SPRINT_19C_VALIDATION.md).
- Node 22 smoke pendente; execução Node 24.15.0 com warning de engine conhecido,
  sem bloqueio funcional. FAILED-run persistence e redesign da UX seguem como follow-ups.

## Sprint 19C.4 — execução MMV longa em background

- Responses background com polling da mesma resposta, intervalo de 2s e deadline total
  configurável via ambiente; timeout HTTP de 60s limitado pelo tempo restante.
- Retry explícito de falhas transitórias apenas no retrieve, estados terminais distintos
  e diagnósticos seguros preservados; sem alterar retenção solicitada (`store:false`).
- Transporte, relógio e sleeper injetáveis; regressões offline de deadline, retries,
  semântica da pesquisa e resolução operacional VW. Brand Connector continua foreground.

## Sprint 19C.3 — diagnósticos de transporte MMV

- Classificação segura de rejeição de request, autenticação/acesso, rate limit, timeout,
  conexão e erro de servidor pelo SDK oficial OpenAI; fallback genérico preservado.
- CLI inclui somente status HTTP validado e elapsed_ms quando disponíveis, sem campos
  textuais da API, mensagens originais, headers, corpo ou cause.
- Testes com erros sintéticos do SDK e regressão de logs do CLI; nenhuma chamada OpenAI,
  operação remota, alteração de request, matcher, connector ou migration.

## Sprint 19C.2 — runtime hardening dos agentes

- Loader compartilhado de ambiente para CLIs Brand Connector/MMV, usando `node:util.parseEnv`,
  arquivo padrão da aplicação web, override opcional e precedência do ambiente existente.
- Identidade interna preservada a partir da entrada; nome oficial observado separado em
  `observedBrandLabel`, sem tabela de equivalências e sem alteração do matcher.
- Diagnósticos por códigos controlados, validação de configuração antes dos clientes reais,
  remoção de segredos nos reports e apresentação informativa do nome observado no Admin.
- Regressões offline para identidade, escopo, ambiente, hard link e diagnósticos.
  Sem mudanças de schema/SQL, chamadas OpenAI ou operações remotas.

## Sprint 19C.1 — migration alinhada ao Staging

Migration Brand Connector renomeada para `20260914172157_sprint_19c_brand_connectors.sql`
conforme a aplicação em Staging confirmada pelo operador. Referências de código,
testes e documentação atualizadas; SQL preservado byte a byte, sem nova migration
ou acesso remoto nesta correção.

## Sprint 19C — Brand Connector Agent (2026-09-14)

- Registry por marca/mercado, criação manual, sync paginado explícito e pausa de monitoramento.
- Discovery e health-check com provider próprio, fixtures sintéticas, reports JSON/Markdown e persistência opt-in na Agent Platform.
- Propostas com validação de domínio/URL e fingerprint determinístico; ACCEPT separado da ativação admin transacional, idempotente e versionada.
- Migration local com RLS, grants mínimos, um ACTIVE por target e bootstrap Toyota/Jeep; nenhuma aplicação remota.
- Resolver operacional para MMV com fallback built-in, parser independente do registry e matcher preservado.
- Admin Marcas, histórico de connectors e visualização estruturada de propostas/evidências.
- Testes locais com mocks e PostgreSQL descartável; limitações dos gates globais registradas na validação 19C. Sem OpenAI real, alterações canônicas, scheduler ou Sprints 20–24.

## Sprint 19B.1 — versão alinhada ao Staging

O operador confirmou a aplicação bem-sucedida no Compra Car Staging, registrada
como 20260913224216_sprint_19b_agent_platform. O arquivo local foi renomeado para
essa versão, com SQL byte a byte preservado e referências atualizadas. Nenhuma
migration nova ou operação remota foi executada nesta correção. Os registros
da 19B abaixo descrevem o estado anterior à aplicação informada pelo operador.

## Sprint 19B — Agent Platform (2026-09-13)

Run/Finding/Evidence/Review genéricos, migration local com RLS sem acesso de
browser, repository operacional e Admin em /admin/agents. Accept/Reject/Defer
são decisões append-only; **não executam proposal nem alteram catálogo**.
COMPLETED congela observações. Bundle usa UUID do report e fingerprints,
rejeita conteúdo conflitante e finaliza somente após persistir o conjunto.
MMV mantém reports locais por default; --persist-findings é opt-in e foi
testado exclusivamente com mocks. Migration não aplicada; zero OpenAI ou
escrita remota/canônica. Nenhum agente futuro ou scheduler implementado.

HEAD inicial 0b81aa8, branch sprint-19b-agent-platform, worktree inicialmente
limpo; sem commit/staging. PENDENTE: PostgreSQL/RLS real e smoke autenticado;
Docker daemon indisponível. Um writer por run; concorrência distribuída e
aggregations no banco são follow-ups. Issue T270 MHEV registrado sem correção.
Implementação, schema, limites, testes e Git: [AGENT_PLATFORM_19B.md](docs/agents/AGENT_PLATFORM_19B.md).

## Sprint 19A.4 — MMV Identity Reconciliation + Agent Platform Blueprint (2026-09-13)

New Product Check Agent mantém nome histórico; sua missão atual é MMV Discovery.
CatalogMmvIdentity projeta marca/modelo/versão normalizados, preservando todas as
productRows. Matching e benchmark contam MMVs, não ocorrências PY/MY. Anos são
observações; POSSIBLE_YEAR_CHANGE não é mais emitido. Product Year Agent será futuro.

Cilindrada é comparada na precisão decimal comum, sem fuzzy. Engine/powertrain
textuais são informativos; componentes estruturados fecham a identidade.
Sem regras Jeep, mapas T270/Hurricane, alterações de provider ou fontes.

Toyota fixture 8/8, Jeep pequena 4/4. Regressão com 18 candidatos Jeep capturados
e catálogo reconstruído (16 rows/13 MMVs): 13 matches, 3 NEW_MODEL, zero falso novo.
**PENDENTE:** catálogo completo da run original (51 rows); apenas seis rows estavam
preservadas no report, outras dez são sintéticas dos casos de aceitação.
Zero OpenAI calls, escrita canônica, migrations e renomeações; sem commit/staging.
HEAD inicial 8140a10, worktree inicialmente limpo.

Blueprint canônico dos cinco agentes, plataforma 19B e revisão humana:
[AGENT_PLATFORM_ARCHITECTURE.md](docs/agents/AGENT_PLATFORM_ARCHITECTURE.md).
[Benchmark](docs/agents/CROSS_BRAND_BENCHMARK.md) · [Validação](docs/agents/SPRINT_19A_VALIDATION.md).

## Sprint 19A.3 — Cross-brand validation / Jeep BR (2026-09-13)

Jeep/BR adicionada ao registry com jeep.com.br, subdomínios DNS por opt-in e
search hints de versões/ficha/configurador/T270/Hurricane. Prompt usa o escopo
do registry; provider existente recebe a política de hosts. Sem troca de modelo.

Matcher, classificação, normalização, agregação, catalog reader e report writer
da 19A.2 preservados. Não há Jeep-specific matcher nem mapa comercial → motor.
Fixtures: Toyota 8/8 e Jeep 4/4 conhecidos reconciliados, zero falsos novos;
uma ambiguidade proposital por marca. Benchmark com gabarito independente do
matcher e taxas exclusivas de fixture, sem impor 100% a pesquisas reais.

Toyota: smoke real validado anteriormente conforme informado pelo operador.
Jeep: **PENDENTE** run real após revisão/autorização. Nesta Sprint: zero OpenAI
calls, zero escrita canônica, zero renomeações; sem commit/staging.
Base observada cf041ee (19A.2 já commitada).
[Benchmark](docs/agents/CROSS_BRAND_BENCHMARK.md) e
[validação](docs/agents/SPRINT_19A_VALIDATION.md).

## Sprint 19A.2 — Deterministic Reconciliation + Finding Aggregation (2026-09-13)

NEW_MODEL agregado por mercado/marca/modelo, com variantes, evidências, maior
confidence relevante e warnings preservados. NEW_VERSION continua por variante.
Matching intersecta trim, propulsão, cilindrada, família de transmissão e tração;
relatórios mostram apenas correspondências sobreviventes. CVT/AT/MT/DHT e
Hybrid Transaxle para HEV têm compatibilidade explícita, sem alterar rótulos.
Alias/pacote informativos permitem NEW_VERSION; identidade incerta exige revisão.

Fixture: 21 candidatos, oito LEGACY_NAMING, três NEW_MODEL agregados, dois
NEW_VERSION com warnings e um AMBIGUOUS. Provider, prompt, modelo e domains
preservados. Zero chamadas OpenAI nesta Sprint, escrita canônica e renomeação.
19A/19A.1 já estão na base c1a27e6; 19A.2 fica sem commit e sem staging.
A divergência PY 2026/2025 no relatório real anterior não deve ser ocultada pelo
matching: anos explícitos continuam gerando POSSIBLE_YEAR_CHANGE.

Decisões e limites: [manual](docs/agents/NEW_PRODUCT_CHECK_AGENT.md).
Testes e gates: [validação](docs/agents/SPRINT_19A_VALIDATION.md).

## Sprint 19A.1 ? Official Discovery Resolution + Legacy Naming (2026-09-13)

Discovery ? Resolution ? matching determin?stico em um agente. Nomenclatura
oficial preservada em officialVersionLabel, com trim/powertrain/motor/propuls?o/
transmiss?o separados. Parser hist?rico conservador; modos EXACT_OFFICIAL e
LEGACY_NAMING exigem correspond?ncia ?nica. Modelo novo pode ter vers?o null.
Taxonomia evita tratar landing pages como modelos; registry inclui media Toyota.
Fixture: oito matches hist?ricos, um NEW_MODEL, um NEW_VERSION e um AMBIGUOUS.
Zero escrita can?nica e zero renomea??o. Pr?ximo smoke OpenAI 19A.1 **PENDENTE**
de autoriza??o manual; o smoke anterior foi informado pelo operador.

Decis?es, limites e futura normaliza??o: [manual](docs/agents/NEW_PRODUCT_CHECK_AGENT.md).
Gates e testes: [valida??o](docs/agents/SPRINT_19A_VALIDATION.md).

## Sprint 19A ? New Product Check Agent / READ-ONLY (2026-09-13)

Agente local Toyota/BR: core com matching determin?stico e contratos de leitura,
adapter-openai com Responses/web search/schema strict e CLI em scripts/agents.
Registry oficial revalidado no core, fixture offline, deduplica??o/fingerprint,
relat?rios JSON/Markdown locais ignorados e telemetria sem secrets. Reutiliza
leitura administrativa paginada incluindo Private/Inactive. Sem escrita
can?nica, migrations, UI ou scheduler. OPENAI_AGENT_MODEL obrigat?rio.

Documenta??o e limita??es: [New Product Check Agent](docs/agents/NEW_PRODUCT_CHECK_AGENT.md).
Gates e compara??o com main: [valida??o 19A](docs/agents/SPRINT_19A_VALIDATION.md).
**PENDENTE:** smoke OpenAI e cat?logo real; execu??o validada com fixture.

## 2026-09-11 — Product State Invariant + Compare Eligibility Row-Limit Fix (Sprint 17R.1)

- refina a regra para **Public requires Active**, substituindo a permissão dos quatro estados da 17R;
- desativação inline grava Active=false e Public=false atomicamente; ativação nunca publica;
  publicação exige Active no UPDATE e despublicação preserva Active;
- aplica a regra ao formulário compartilhado e à validação core/server, mantendo admin-only,
  pending, filtros e erros acessíveis; desativação também expira o catálogo imediatamente;
- adiciona CHECK `products_public_requires_active` em migration local, sem modificar registros;
- corrige o truncamento de `product_specs` no Comparar com paginação explícita de produtos e
  associações em lotes de 500, `specs!inner` com spec ativa e acumulação apenas de IDs elegíveis;
  a ausência de FK product_specs → products impede o join direto preferido; sem N+1 ou alteração de Max Rows;
- adiciona regressão HTTP com teto de 1.000 linhas usando o cliente Supabase instalado, testes de
  transições, concorrência, formulário, cache e constraint. Ver Modelo/latest/preços/specs/RLS intactos.

## 2026-09-11 — Catalog Visibility & Inline Product Status (Sprint 17R)

- torna Public o único flag de visibilidade em Comparar/IDs e Ver Modelo, mantendo specs e preço
  público vigente respectivamente; latest ocorre após a seleção do conjunto público elegível;
- mantém Active/Public independentes no core e no formulário compartilhado;
- transforma os badges administrativos em toggles com autorização admin, payload estrito de um
  boolean, timestamp, proteção contra clique duplicado e erros acessíveis, preservando filtros;
- expira imediatamente o cache do catálogo após publicação inline e edição completa usando a API
  do Next 15.5.20 instalado;
- cobre confidencialidade entre gerações, estados, queries seller, gravação parcial, autorização,
  cache aquecido e interação dos controles; nenhuma alteração de dados, preços/specs/RLS ou migration.

## 2026-09-09 — Operator Product Matching (Sprint 15C.3)

- reutiliza seletor Admin na tabela para resolver pendentes por escolha explícita;
- apresenta candidatos por marca/modelo/PY/MY e fallback paginado do catálogo com guard Admin;
- mantém source e Product resolvido separados, com OPERATOR_MATCHED somente no preview;
- adiciona contadores, Próximo pendente, troca/desfazer e PRODUCTS_RESOLVED sem Apply;
- valida sete casos Jeep no navegador local e adiciona testes Core, adapter e Web;
- sem aliases, matching aproximado, edição do XLSX ou persistência comercial.

## 2026-09-09 — Product Resolution (Sprint 15C.2)

- conclui a aceitação da Jeep no Staging: 0 diagnósticos estruturais, 41 NOT_FOUND e demais estados
  zerados; lista integral e observações humanas documentadas, XLSX externo preservado;
- resolve identidades completas de Products pelo helper administrativo existente, sem aproximação;
- adiciona leitura batch read-only de identidades com paginação e verificação de completude;
- mostra status, reason codes, candidatos e Product Compra-Car ao lado da identidade documental;
- bloqueia pares de anos parciais antes da consulta e mantém Issues separados;
- adiciona regressões Core, adapter e Web; nenhuma escrita comercial ou Apply.

## 2026-09-09 — Canonical XLSX Confidence (Sprint 15C.1c)

- corrige o tipo serializado e o validator de `CommercialImportContract/1` para aceitar exatamente
  `green/yellow/red` nas sheets Products, Policies e Offers, alinhados ao prompt e à calibração;
- compartilha o vocabulário entre tipo e validação, preservando diagnóstico `INVALID_VALUE` para
  valores desconhecidos, bandas antigas e variantes de caixa;
- atualiza fixture sintético e adiciona regressões de parsing/validação e preview Web;
- valida a Jeep auditada local (41 Products, 93 Policies, 65 Offers): 199 erros de confidence antes,
  zero diagnósticos estruturais depois; arquivo real intacto e não versionado.

## 2026-09-09 — Structured Policies Upload & Preview (Sprint 15C.1b)

- organiza Importações em Cartas comerciais (rota PDF preservada) e Políticas estruturadas (Excel);
- adiciona upload Admin em memória até 25 MiB, parsing/validação Core e preview tipado;
- separa diagnósticos estruturais dos Issues comerciais e mostra produtos aguardando resolução;
- cobre o fluxo com fixture sintético compartilhado, sem persistência, Apply ou novas dependências.

## 2026-09-08 — Commercial XLSX Parser + Structural Validator (Sprint 15C.1)

- adiciona o boundary puro em memória `CommercialImportContract/1`, com tipos explícitos para
  Metadata, Products, Policies, Offers, memberships, Issues e Evidence;
- lê o XLSX canônico via OpenXML, exige as sete sheets e todos os headers congelados, ignora somente
  `README` e rejeita omissões, duplicidades, sheets/colunas extras e tipos primitivos inválidos;
- valida versão, formatos, vocabulários comerciais já existentes, chaves únicas e referências
  Product/Policy/Offer sem resolver Product, MSRP ou parâmetros financeiros;
- mantém UI, valuation, Product Resolution, Apply, Supabase, migrations, Policies/Offers persistidas e
  `Legacy` inalterados.

## 2026-09-03 — Token & Throughput Efficiency (Sprint 10R.6)

- adiciona telemetria segura por request e agregados de tokens/duplicação, sem registrar PDF, excerpts
  comerciais ou secrets;
- introduz `CommercialTableIR/1` in-memory, coalescing determinístico por escopo comercial e contexto
  seletivo capaz de omitir o PDF somente quando uma IR populada é fornecida;
- mantém o prompt ativo em v11 e adiciona apenas um candidato v12 medido, 49,1% menor, sem remover as
  regras comerciais da 10R.5;
- preserva Unit Extractions válidas antes de falha parcial, serializa completed/pending/failed units e
  permite resume sem chamar novamente unidades concluídas;
- adiciona budget guard opt-in com tetos Jeep de 300k tokens, 10 calls e custo configurável;
- benchmark determinístico projeta 25 → 10 calls e ~2,33M → 253.657 tokens; nenhuma chamada paga,
  migration, alteração em `Legacy`, Supabase/Staging, commit ou push foi realizada.

## 2026-09-01 — Commercial Knowledge Calibration (Sprint 10R.5)

- adiciona integralmente o handbook comercial v0.1 e traduz suas regras para uma instrução operacional
  compacta de Unit Extraction v11; Document Map fica em v5 e Semantic Reconciliation permanece
  determinística no contrato v1, sem novo prompt;
- adiciona sidecar Core puro e não persistido para retail-only/allowlist, classificação conservadora,
  composição AND/OR, ownership por produto, dealer participation, inferência matemática amarela,
  hierarquia de evidência, estoque e deduplicação sem cruzar produtos;
- mantém planner, limites, timeout, canonicalizer, schemas, Domain Mapping, banco e persistência
  inalterados;
- preserva o Golden corpus anterior e adiciona 13 casos calibrados de geometria de tabela para Jeep,
  BYD, GWM, Geely e VW;
- estende o benchmark com green/yellow/red e `issuesByReasonCode`, sem fazer confidence alterar o PASS
  comercial baseado em recall crítico, precision, composition e provenance;
- conclui todos os gates determinísticos. O preflight inicial sem model/path não iniciou a rodada;
  posteriormente, uma execução Jeep autorizada completou 22 Unit Extractions válidas e parou em
  `UNIT_EXTRACTION_ORCHESTRATION_TIMEOUT`, antes do intermediate final e do Golden Benchmark;
- registra para essa execução aproximadamente 2,33M tokens, 25 provider calls e cerca de USD 7
  observados externamente, sem score real de accuracy, Supabase/Staging, migration, `Legacy` ou escrita
  comercial.

## 2026-08-30 — Par atômico de anos na Unit Extraction (Sprint 10R.4)

- adiciona diagnóstico opt-in e read-only de anos por unit nos estados raw, reconstructed,
  pre-canonical e canonical validation, limitado a contexto estrutural, identidade comercial, anos,
  página de evidência e flags de confiança;
- comprova em execução Jeep v9 que pares parciais já vinham do provider e atravessavam reconstruction e
  canonicalization sem alteração, sendo corretamente rejeitados pelo validator `incompleteYearPair`;
- versiona somente a instruction de Unit Extraction para v10: PY/MY são um par atômico, expressões
  inequívocas `26/27` e `26/26` geram ambos os anos, lados isolados preservam `rawYearText` sem par
  estruturado e com review, e header explícito pode governar rows com provenance;
- preserva o validator e o canonicalizer fail-closed, sem inferência automotiva, reparo ou preenchimento
  silencioso do ano ausente;
- na única tentativa real pós-correção, 17 Unit Extractions concluíram canonical validation, sem pares
  parciais; o pipeline parou no novo blocker `UNIT_EXTRACTION_ORCHESTRATION_TIMEOUT`, antes de Merge,
  Semantic Reconciliation, benchmark, Domain Mapping ou persistência.
- registra o warning local conhecido: o checkpoint roda em Node `v24.18.0`, enquanto o monorepo exige
  Node `22.x`; o pnpm reporta `Unsupported engine` sem invalidar os gates concluídos.

## 2026-08-30 — Referential closure de metadata do Document Map (Sprint 10R.3)

- adiciona preflight diagnóstico read-only para `titleHints`, `issuerHints`, `competenceHints` e
  `validityHints` nos estados raw, reconstructed, pre-canonical e canonicalized;
- registra somente contagens, paths, fingerprints SHA-256 truncados e existência da definição, sem
  valores comerciais, IDs brutos, excerpts, PDF bytes ou secrets;
- reforça no Document Map prompt v5 que todo ID local referenciado precisa de definição correspondente
  no mesmo artifact, sem exigir IDs canônicos do provider;
- preserva canonicalizer e validators fail-closed: referências órfãs continuam causando failure e não
  são filtradas, substituídas ou reparadas;
- confirma em execução real que o blocker de metadata foi superado e registra o novo primeiro blocker
  em Unit Extraction: seis veículos da `unit-0002-table` com par de anos incompleto.

## 2026-08-30 — Correção do fan-out de contexto Jeep (Sprint 10R.2)

- adiciona diagnóstico estrutural seguro ao limite de páginas contextuais, com tipo da unit, páginas,
  contagens e origens agrupadas, sem conteúdo comercial ou secrets;
- corrige a propagação de notas para respeitar escopo de tabela e o conjunto completo de sections,
  evitando que co-membership ampla transforme notas locais em regras de todas as units;
- representa notas `DOCUMENT_WIDE` multipágina por source blocks reais de uma página canônica, mantendo
  o `noteId` e a provenance integral no Document Map sem fan-out de todas as páginas;
- mantém `maxContextPagesPerUnit = 4`, regras globais, footnotes, headers herdados e edges direcionais;
- valida o mapa Jeep real com 37 units e registra que a segunda tentativa parou em um novo blocker de
  canonicalização do Document Map, antes de Unit Plan ou qualquer escrita externa.

## 2026-08-30 — Golden benchmark documental e diagnóstico Jeep (Sprint 10R.1)

- transforma o corpus golden existente em benchmark determinístico de
  `CommercialDocumentExtraction/1`, com matching semântico por documento, página, canal, veículo,
  tipo, valor e unidade, além de proveniência e composição AND/OR;
- exige recall crítico, precisão, composição e proveniência em 100% para `PASS`, com relatório JSON,
  resumo legível e diagnósticos explícitos para fatos ausentes, incorretos ou inesperados;
- reforça minimamente o prompt de Unit Extraction para separar preço público/referência de
  promocional/cliente, preservar canal e composição e preferir ambiguidade a inferência;
- adiciona harness Jeep local, opt-in e somente em memória, que interrompe antes do Domain Mapping e
  não acessa staging ou Supabase;
- registra a única execução real: Document Map concluído e Unit Plan interrompido por
  `COMMERCIAL_EXTRACTION_UNIT_CONTEXT_LIMIT_EXCEEDED`; não houve retry, extração de unidade, merge,
  reconciliação semântica, score golden ou persistência comercial.

## Unreleased — Vehicle/specs matrix dry-run

- adiciona leitura local e somente leitura de `Legacy/staging.csv`, preservando a alternativa remota;
- usa `SC_0005`/`SC_0006` como anos autorais, mantém unknown spec codes não bloqueantes e gera relatório detalhado em `temp/` sem escrita no Supabase.
- reconcilia deterministicamente os 320 specs do App com a auditoria do Excel e os 293 códigos da
  matriz, preservando tipos/metadados do App e expondo conflitos sem fuzzy matching;
- documenta o plano não persistido `PW_0045 = REEV` / `PW_1045 = AT`, a exclusão dos aliases de
  torque em kgfm e o runbook de validação e apply futuro;
- valida os 276 veículos contra o catálogo candidato com zero unknown spec code, sem migration,
  alteração de `Legacy`, escrita no Supabase, commit ou push.
- refina o parser com extração conservadora do ratio de `EX_0004`, decoração `inch`, zero binary e
  resolução exclusiva de scales por `spec_set`, preservando TBD/TBC, texto e malformed em review;
- consolida baseline e membro explícito sem duplicidade, reporta conflitos reais e mantém raw values
  agregados no artifact para auditoria antes de qualquer apply.
- corrige a identidade de scale para `group_name + equipment_group + spec_set`, separando Front e
  Rear Fog Lamps e removendo 29 falsos conflitos sem alterar os 34 conflitos reais restantes;
- adiciona auditoria read-only dos casos Tilt Down, Parking Camera, binary textual e malformed contra
  Products/product_specs do App, sem usar os resultados para promoção automática.
- incorpora no perfil exclusivo `legacy-staging-csv` as quatro decisões finais para Tilt Down,
  Parking Camera, `CO_0033` e `SF_0041`, preservando raw e rule ID no artifact;
- encerra o dry-run pré-apply com zero conflito de scale, zero unknown e somente 13 valores
  pending/malformed não promovidos.
- executa o apply transacional no Staging após checkpoint e ensaio com rollback, chegando a 321 specs,
  277 products e 37.949 product_specs;
- canonicaliza associações numeric na fronteira persistível conforme `numeric(14,4)`, preservando no
  artifact o valor calculado anterior e o marcador de redução de precisão;
- regenera o artifact e valida o Staging em modo read-only com `artifact_match=true`, zero diferenças
  numeric, zero associações ausentes/inesperadas e nenhuma nova escrita; as 478 reduções de precisão de
  `PW_0035`/`PW_0036` são o arredondamento canônico esperado, sem necessidade de rollback.

## 2026-08-30 — Refinamento dos formulários de veículo (Sprint 14H)

- alinha Novo e Editar Veículo à surface, campos, labels e hierarquia de ações do design system
  consolidado, mantendo um único formulário compartilhado e largura máxima adequada;
- organiza Marca, Modelo e Versão na primeira linha desktop e Ano produção, Ano modelo, Ativo e
  Público na segunda, com controles compactos e reflow seguro em 390, 360 e 320px;
- preserva normalização, duplicidade, acoplamento Ativo/Público, validação produção/modelo, ações,
  autorização, domínio, banco, Supabase e demais fluxos funcionais;
- adiciona cobertura estrutural para geometria compartilhada, ordem dos campos, densidade responsiva
  e hierarquia action/commit.

## 2026-08-30 — Nova regeneração dos ícones PWA pelo master do usuário

- preserva byte a byte o novo `app-icon-master.png` 1134×1134, SHA-256
  `2FCA372E70FA47C6602FE6D89C987ABA3083B4193EB8B549E74AD95D811E407D`, após remoção deliberada dos
  derivados anteriores pelo usuário;
- recria os PNGs 192, 512, maskable 512, Apple 180 e icon 512 do Next exclusivamente por Lanczos3,
  com canvas integral, RGB opaco e sem crop, zoom, reposicionamento, sharpening ou IA;
- neutraliza README e teste para não dependerem de cor ou conteúdo visual de masters anteriores,
  preservando validações estruturais de formato, dimensões, alpha, paths e maskable;
- mantém manifest, metadata, filenames, comportamento PWA, auth, banco, Supabase e `Legacy`
  inalterados.

## 2026-08-29 — Derivados do master PWA atualizado pelo usuário

- preserva byte a byte o novo `app-icon-master.png` 1134×1134 fornecido pelo usuário, SHA-256
  `77D3AFEF1A8AC2D34332934D1C92E64D7233F203E926F15A62118A944E69351F`;
- regenera exclusivamente por Lanczos3, sem crop, reposicionamento, padding, sharpening ou IA, os
  derivados 192, 512, maskable 512, Apple 180 e icon 512 do Next;
- mantém todos os derivados em PNG sRGB de três canais, sem transparência, preservando canvas,
  proporções, background e safe area integrais do master;
- mantém filenames, manifest, metadata, identidade, comportamento PWA, auth, banco, Supabase e
  `Legacy` inalterados.

## 2026-08-28 — Reinstalação PWA após remoção (Sprint 14G.4)

- mantém “Instalar aplicativo” oculto somente durante execução standalone e restaura a ação quando o
  site volta a ser aberto no navegador após a remoção da PWA;
- reavalia a estratégia de instalação em `pageshow` e no retorno de visibilidade, sem gravar estado
  permanente de instalação ou recusa;
- preserva o prompt nativo quando `beforeinstallprompt` existe e usa as instruções compartilhadas no
  Android/Chromium, iOS/iPadOS e Chromium desktop quando o evento não está disponível;
- mantém onboarding pós-convite, posição/densidade/acessibilidade do User Menu, manifest, metadata,
  ícones, standalone, auth, Supabase, banco e demais domínios inalterados.

## 2026-08-28 — Instalação pelo menu da aplicação (Sprint 14G.3)

- adiciona “Instalar aplicativo” antes de “Sair” no menu do usuário somente quando há prompt nativo
  ou orientação manual útil, mantendo a densidade e os touch targets existentes;
- reutiliza `usePwaInstall` para prompt Chromium, detecção standalone/iOS/iPadOS e fallback mobile,
  sem duplicar listeners ou estado de instalação;
- extrai as instruções compactas compartilhadas pelos entry points pós-convite e User Menu e oculta
  a ação em standalone ou desktop sem suporte;
- preserva onboarding 14G.2, logout, manifest, metadata, ícones, auth, Supabase, banco, offline,
  comparação, PDF, pricing, Import Engine e `Legacy`.

## 2026-08-28 — Oferta de instalação pós-convite (Sprint 14G.2)

- insere uma etapa opcional no `AuthShell` somente depois da criação e ativação bem-sucedidas da
  senha de um novo convidado, antes do destino autenticado normal;
- dispara o prompt nativo quando disponibilizado pelo navegador, apresenta instruções manuais no
  iOS e em mobile sem prompt, e segue direto em standalone ou desktop sem mecanismo útil;
- mantém “Agora não” como saída imediata e deixa a instalação posterior a cargo da opção já
  disponível no menu do navegador, sem persistência adicional;
- preserva manifest, ícones, metadata, menu da aplicação, lifecycle de senha, scanner-safe invite,
  Supabase, banco, roles, comparação, PDF, pricing, Import Engine e `Legacy`.

## 2026-08-28 — Ícone PWA fornecido pelo usuário (Sprint 14G.1)

- substitui o monograma temporário pelo app icon aprovado: carro frontal graphite sobre fundo
  uniforme `#9ABCC8`, sem texto, crop, reposicionamento ou cantos arredondados;
- preserva a exportação aprovada `icone_temp.png` byte a byte como master 1134×1134 e gera por
  resampling de alta qualidade os derivados 192, 512, maskable 512, Apple 180 e icon 512 do Next;
- reutiliza a safe area original para maskable, centraliza os paths consumidos por manifest/metadata
  e remove os três SVGs de monograma sem alterar comportamento PWA;
- mantém manifest, standalone, scope, start URL, theme/background, auth, responsive, domínio,
  Supabase, banco, PDF, Import Engine e `Legacy` inalterados.

## 2026-08-28 — Mobile, responsive e web app instalável (Sprint 14G)

- centraliza nome provisório, descrição e cores de instalação e substitui o manifest legado por uma
  configuração full-scope `standalone`, com `start_url` neutra e metadata Apple/Next;
- adiciona os assets PNG provisórios de 192px, 512px, maskable e Apple touch icon, derivados de um
  monograma `CC` simples em azul/graphite e preparado para substituição;
- amplia apenas em coarse pointers os alvos próprios de topbar, context switcher, menu de usuário e
  navegação, mantém inputs mobile em 16px e confina dialogs ao viewport com scroll interno;
- preserva scroll horizontal local em tabelas/comparação, sticky somente desktop, fluxos, auth,
  domínio, banco, Supabase, Import Engine, PDF aprovado e `Legacy`;
- documenta breakpoints, instalação Android/iOS, ausência deliberada de offline, dívida visual do PDF
  e QA visual autenticado/dispositivo real ainda pendente.

## 2026-08-28 — Boundaries verticais do PDF (Sprint 14F.5)

- reserva explicitamente a altura real do header fixo antes do conteúdo, eliminando a sobreposição
  sobre a primeira row ou categoria sem reintroduzir separadores;
- faz a row governar a altura das células, que passam a se esticar dentro dela sem `minHeight`
  concorrente, confinando o background de vantagem antes da categoria seguinte;
- preserva palette, tipografia, densidade, markers, modos, orientação e regras de paginação.

## 2026-08-28 — Cor de seções e simplificação do header PDF (Sprint 14F.4)

- remove completamente a bottom rule graphite do header repetido, sem substituir por outra barra;
- mantém o destaque azul suave da referência e a hierarquia por fundos, tipografia, spacing e
  divisores verticais sutis;
- troca category headers para azul oficial `#9ABCC8` com texto graphite `#1A1D21`, preservando
  densidade, largura, paginação e checks de vantagem em laranja `#EF7732`.

## 2026-08-28 — Helper de busca e regra contínua do PDF (Sprint 14F.3)

- remove a superfície visual do helper vazio da busca do vendedor, mantendo a superfície apenas para
  loading, erro, limite e resultados de uma query;
- ancora uma única regra graphite absoluta dentro da row fixa do header PDF, com largura numérica da
  tabela e camada acima do destaque azul da referência;
- preserva busca, seleção, markers de Diferenças, categorias, orientação, fonte e paginação.

## 2026-08-28 — Parsing numérico canônico de specs (Sprint 14F.2)

- centraliza o parsing de números reais, texto pt-BR e texto canônico antes da persistência de specs;
- corrige `PW_0005` em `cc`: `"2.000"` passa a ser armazenado como `2000`, permitindo apresentação
  `2.000 cc`, sem conversão implícita por magnitude;
- preserva células numéricas como numbers, rejeita lixo e parsing parcial e exige contexto explícito
  quando ponto pode representar milhar pt-BR ou decimal canônico;
- mantém `product_specs.value numeric(14,4)`, sem migration ou alteração dos dados atuais de staging.

## 2026-08-28 — Markers em Diferenças e headers PDF (Sprint 14F.1)

- restaura markers objetivos de referência e concorrentes nas linhas semanticamente diferentes,
  onscreen e no PDF, reutilizando os outcomes e flags existentes sem alterar o filtro;
- fixa uma regra graphite explícita no header repetido do PDF e fecha as faixas graphite de categoria,
  evitando depender da renderização implícita de borders em quebras de página;
- preserva Vantagens restrito à referência, Complete com todos os markers, fonte mínima, orientação,
  paginação, sharing pipeline, formatters, domínio, Supabase, banco e `Legacy`.

## 2026-08-28 — Redesign visual do PDF de comparação (Sprint 14F)

- alinha o PDF à identidade white/graphite/blue/orange, com brand slot substituível, hierarquia
  editorial compacta, data de geração, cabeçalho repetido e paginação;
- preserva legibilidade em A4 retrato para 2 veículos e A4 paisagem para 3–4, mantendo labels e
  valores principais em 9pt e separando marca/modelo, versão e ano produção/modelo;
- transporta Completa, Diferenças e Vantagens até a rota e filtra pelo mesmo view model da tela,
  inclusive no download e compartilhamento, com compatibilidade para `highlights=true`;
- mantém vazios filtrados como PDFs válidos e preserva engine, formatters, pipeline server-side,
  filename, autenticação, contratos, Supabase, banco e `Legacy`.

## 2026-08-28 — Hierarquia semântica de botões (Sprint 14E.3)

- separa tamanho funcional (`action`, `commit`, `micro`) de variante visual no primitive compartilhado;
- consolida Action em 32px/semibold, Commit em 36px/medium e Micro em 30px/semibold no desktop,
  preservando mínimo de 44px em coarse pointers;
- alinha Nova importação e Novo usuário em `action + interactive` e migra ações representativas de
  Veículos, Pricing, Policies, Specs, Seller Selection e tabelas sem vincular tamanho à cor;
- mantém `compact` como alias transitório de Micro e preserva laranja exclusivamente para atenção.

## 2026-08-28 — Alinhamento final de Pricing e Policies (Sprint 14E.2)

- normaliza o combobox administrativo de veículo com `ui-field`, alinhando sua altura, tipografia,
  border, radius e foco aos campos adjacentes de preços e competência;
- adiciona padding horizontal à form section de Criar políticas sem reintroduzir card nesting;
- compacta tipografia e ação de Preço válido e reorganiza o estado vazio para ação seguida de
  mensagem auxiliar, preservando comportamento e touch targets coarse.

## 2026-08-28 — Correção visual de Pricing (Sprint 14E.1)

- ancora o header do ledger de preços ao scrollport próprio, com `th` sticky em `top: 0`, reutilizando
  a arquitetura já validada no catálogo de Veículos;
- remove o sticky global indevido do header da Entrada de preços, mantendo header e linhas no mesmo
  fluxo compacto e eliminando o recorte da primeira linha;
- transforma Modelo/versão, Competência e Preço válido em uma única form section horizontal,
  removendo o card nesting e reduzindo substancialmente a altura inicial de Criar políticas;
- preserva sorting, paginação, ações, status, regras de pricing, contratos, autorização, Supabase,
  Import Engine, Auth, PDF e `Legacy`.

## 2026-08-28 — Consolidação visual das telas restantes (Sprint 14E)

- compacta listas e grids de Preços e Políticas sem alterar cálculo, lifecycle ou persistência;
- transforma Importações em uma superfície administrativa densa, reduz cards aninhados e alinha
  filtros, upload, documentos, status e ações aos primitives compartilhados;
- faz cleanup conservador em Usuários e consolida o dialog de convite, preservando ações e estados;
- reforça a identidade azul em Auth, ações interativas, uploads e badges informativos, mantendo
  grafite estrutural, laranja raro e cores semânticas de status;
- adiciona primitives genéricos de form grid/section, table frame e informational badge; banco,
  Supabase, contratos, domínio, autorização, dashboard, PDF e `Legacy` permanecem inalterados.

## 2026-08-27 — Correção de Vantagens e refinamento responsivo

- recupera a semântica histórica: Vantagens mostra somente vantagens objetivas do primeiro veículo,
  usando `hasReferenceAdvantage` do engine existente, inclusive com 3 ou 4 veículos;
- limita o check laranja à coluna da referência nesse modo, sem alterar Completa ou Diferenças;
- reorganiza a topbar estreita com grid explícita, marca compacta e gatilho “Mais” responsivo;
- compacta segmented control e ações da comparação para 30px no desktop, preservando 44px em
  dispositivos coarse e adicionando padding horizontal discreto à toolbar.

## 2026-08-27 — Modos e formatação da comparação

- adiciona os modos URL-backed Completa, Diferenças e Vantagens num segmented control acessível;
- decide Diferenças por valores semânticos brutos e mantém Vantagens estritamente apoiado nos outcomes
  do engine existente, omitindo categorias vazias;
- compacta a tabela light-first, preserva sticky/scroll horizontal local e usa laranja somente no
  pequeno marcador acessível de vantagem;
- centraliza apresentação numérica pt-BR por spec code, sem alterar armazenamento, unidade, contratos
  ou o PDF visual.

## 2026-08-27 — Busca unificada de veículos do vendedor

- substitui Marca → Modelo → Versão → Adicionar por busca tokenizada em marca, modelo e versão, com
  inclusão em um toque sobre o catálogo público/elegível autorizado e cacheado;
- apresenta selecionados numa lista ordenada compacta, identifica o primeiro como Principal, preserva
  produção/modelo e oferece remoção acessível com promoção implícita do próximo veículo;
- consolida quatro veículos como limite da seleção, mantém mínimo de dois e preserva a ordem enviada à
  comparação;
- adiciona a variante compartilhada `interactive` em azul oficial com texto grafite, mantendo laranja
  exclusivo para atenção e o primitive primary existente sem impacto global.

## 2026-08-27 — Sticky estrutural e grid de especificações

- substitui os offsets acumulados do catálogo por um workspace desktop com header e toolbar em trilhos
  naturais e um único scrollport vertical/horizontal para a tabela;
- mantém o header semântico sticky no scrollport da própria tabela, sem cópia visual ou recorte por um
  ancestral de overflow concorrente;
- limita a grid interna de specs a 52rem, compartilha a origem de uma value column de até 22rem e
  reserva um slot consistente de 4rem para unidades numéricas;
- alinha o padding da toolbar de specs com categories e fields, preservando a densidade vertical.

## 2026-08-27 — Sticky layout e densidade de especificações

- centraliza o stack sticky administrativo e elimina offsets mágicos que cortavam o header do catálogo;
- muda ações primary para graphite e preserva azul para informação/seleção;
- compacta toolbar, categorias, linhas, controles e tri-state da entrada de especificações.

## 2026-08-27 — Busca e UX do catálogo de veículos

- substitui Marca/Modelo/Versão por busca unificada automática com debounce e filtros booleanos imediatos;
- compacta toolbar, tabela, status e ações do catálogo, preservando rotas e autorização;
- padroniza globalmente pares de ano como produção/modelo e remove `#466F7D` da paleta independente.

## 2026-08-27 — Shell e navegação da aplicação

- consolida marca, troca de contexto autorizada e conta/logout em uma topbar compartilhada e compacta;
- limita a sidebar administrativa à navegação local, com estado ativo discreto e menu móvel;
- adiciona hierarquia semântica de canvas, surface elevada e seleção, além de microações mais densas.

## 2026-08-27 — Design system e densidade light-first

- centraliza paleta semântica, tipografia Inter temporária, densidade, radius e estados visuais;
- adiciona primitives compartilhadas para buttons, fields, surfaces, badges e tabelas densas;
- adapta shells e autenticação à interface clara e reserva o laranja para vantagem/atenção.

## 2026-08-27 — Aceite de convite resistente a scanners

- torna o GET inicial do convite não consumidor e exige confirmação explícita antes de `verifyOtp`;
- guarda o hash por curto prazo em cookie HttpOnly separado e preserva o onboarding `pending → active`.

## 2026-08-25 — Hardening do ciclo de recuperação de senha

- apresenta feedback controlado para rate limits do Supabase Auth também no envio de convites
  administrativos, reutilizando a mesma taxonomia tipada do recovery;
- torna o recovery resistente a scanners de e-mail: o primeiro GET apenas guarda o hash em cookie
  HttpOnly curto e a verificação do OTP ocorre somente após confirmação explícita por POST;
- trata rate limits de envio do Supabase com mensagem administrativa controlada e preserva a resposta
  pública neutra contra enumeração;
- alinha recovery hospedado ao padrão SSR `TokenHash + verifyOtp(type='recovery')`;
- adiciona “Esqueci minha senha” com resposta neutra contra enumeração;
- registra solicitações em `profiles.password_recovery_requested_at`, limpa o indicador após troca de
  senha e preserva integralmente o status de acesso;
- exibe a redefinição pendente separadamente na tabela e nos cartões administrativos.

## 2026-08-24 — Correção SSR do aceite de convite

- troca o callback de convite administrativo de code/PKCE para `TokenHash + verifyOtp`, compatível com
  links abertos em outro navegador ou dispositivo;
- constrói redirects de convite e recovery a partir das callbacks externas confiáveis configuradas,
  evitando o origin interno do proxy Railway;
- documenta o template obrigatório de Invite User no Supabase.

## 2026-08-24 — Ajuste visual de QA em usuários administrativos

- evita que o menu de ações da tabela desktop seja recortado pelo container e centraliza verticalmente
  o conteúdo das linhas, preservando cartões móveis, ações e cantos arredondados.

## 2026-08-24 — Ambiente online de testes (Sprint 13)

- prepara o deploy Railway com Node 22, pnpm fixado e healthcheck dedicado em `/api/health`, fora do
  middleware autenticado e sem dependência do Supabase;
- completa o template `staging` com callbacks separadas de convite e recuperação;
- documenta arquitetura, variáveis, Supabase Auth, migrations e checklist repetível do beta hospedado;
- registra deploy real, inspeção remota e testes de e-mail como validações operacionais pendentes sem
  acesso autenticado aos provedores.

## 2026-08-24 — Aceite, onboarding e recuperação de senha (Sprint 12C)

- adiciona callbacks PKCE separados em `/auth/callback/invite` e `/auth/callback/recovery`, com sessão SSR e destinos internos fixos;
- adiciona formulários móveis de senha em `/auth/invite` e `/auth/recovery`, sem user ID, tokens ou credenciais privilegiadas no browser;
- ativa condicionalmente somente profiles `pending` após senha de convite definida; recovery nunca altera status e disabled permanece disabled;
- trata links inválidos, repetição idempotente e falha parcial senha-atualizada/ativação-falhou sem armazenar ou registrar senhas;
- não requer migration e mantém signup público inexistente.

## 2026-08-24 — Pedidos de convite (Sprint 12B)

- adiciona `user_invite_requests` com ownership RLS, histórico, transições pending→approved/rejected e unicidade parcial de e-mail pendente;
- permite ao usuário ativo solicitar e acompanhar convites sem criar Auth user imediatamente;
- adiciona fila em `/admin/users`, aprovação/rejeição condicional e reutiliza o convite 12A com role fixa `seller`;
- preserva falhas parciais/concor­rência de forma diagnosticável, sem aprovação automática ou onboarding 12C.

## 2026-08-24 — Ações administrativas de usuários (Sprint 12A.3)

- torna “Novo usuário” funcional com convite oficial do Supabase Auth, profile automático ajustado
  para nome/role selecionados e status inicial `pending`;
- adiciona alteração de role, ativação/desativação de acesso e solicitação de recuperação de senha por
  Server Actions autorizadas, com revalidação de `/admin/users`;
- bloqueia auto-desativação, auto-rebaixamento, remoção do último admin ativo, mutação de pending e de
  profiles ausentes/inválidos;
- adiciona menus responsivos e dialogs de confirmação, feedback controlado e redirects de e-mail
  configurados por `AUTH_INVITE_REDIRECT_URL` e `AUTH_RECOVERY_REDIRECT_URL`;
- preserva o trigger existente de criação de profiles e não adiciona migration, senha administrativa,
  signup público ou reparo implícito de inconsistências.

## 2026-08-24 — Administração de usuários somente leitura (Sprint 12A.2)

- adiciona `/admin/users` como workspace administrativo protegido e alimentado exclusivamente por
  `loadAdminUsers()`;
- apresenta usuários em tabela semântica no desktop e cartões compactos no mobile, com nome, e-mail,
  role, status, criação e último acesso;
- torna profiles ausentes ou inválidos visíveis sem aplicar role/status permissivos;
- adiciona estados controlados de carregamento, erro e lista vazia, além de formatação brasileira e
  ordenação determinística por criação mais recente;
- ativa o módulo na navegação e mantém “Novo usuário” desabilitado até a Sprint 12A.3. Nenhuma
  mutação administrativa ou migration foi adicionada.

## 2026-08-24 — Fundação administrativa de usuários (Sprint 12A.1)

- adiciona `AdminUserDto`, compondo identidade do Supabase Auth com nome, role e status de
  `public.profiles`, sem duplicar email ou timestamps no profile;
- representa profiles ausentes ou inválidos explicitamente e mantém role/status nulos nesses casos,
  sem conceder autorização implícita;
- adiciona adapter paginado sobre `auth.admin.listUsers()` com uma consulta de profiles por lote,
  tratamento sanitizado de erros e validação dos enums existentes;
- cria cliente Auth Admin em módulo `server-only`, reutilizando `SUPABASE_URL` e
  `SUPABASE_SERVER_KEY` sem expor credenciais `NEXT_PUBLIC_*`;
- adiciona operação de aplicação que executa `requireRole('admin')` antes de criar o cliente
  privilegiado ou consultar usuários;
- cobre mapping, opcionais, inconsistências, paginação, falhas e autorização. Nenhuma migration,
  policy, view, signup, convite ou UX de gestão foi criada.

## 2026-08-24 — Download e compartilhamento nativo do PDF

- substitui a ação genérica `Gerar PDF` por `Baixar PDF` e `Compartilhar`, com SVGs inline,
  touch targets de 44 px e reorganização responsiva na toolbar;
- mantém uma única URL construída por `buildComparisonPdfUrl`, preservando todos os parâmetros
  `vehicles` e `highlights=true` quando ativo;
- baixa diretamente a rota `/comparar/pdf` com filename `comparacao-veiculos.pdf`, sem gerar Blob no
  client para o fluxo de download;
- implementa compartilhamento explícito via `fetch` → `Blob` → `File(application/pdf)` →
  `navigator.canShare` → `navigator.share`, com estado `Preparando...` e bloqueio de cliques;
- usa download como fallback para ausência de file sharing, resposta/fetch falhos ou erro técnico,
  mas trata `AbortError` como cancelamento voluntário sem download;
- adiciona testes isolados das APIs de browser, URL, filename/MIME, fallback, cancelamento e estado
  visual, sem link público, Storage, persistência ou integração específica com aplicativos.

## 2026-08-24 — Otimização mobile do PDF de comparação

- substitui A4 portrait pelo formato vertical customizado de 480 × 853 pt, com 10 pt de margem
  lateral e tabela estrutural de 460 pt;
- adota primeira coluna de 220 pt e colunas de 120 pt para dois veículos ou 80 pt para três,
  preservando a ordem e o primeiro veículo como referência;
- permite labels em até duas linhas com fonte 8,5/8/7,5 pt, rows de altura variável e valores
  centralizados, sem renderizar o `equipmentGroup` redundante;
- aumenta discretamente o header para nomes de veículos em duas linhas e separa seus blocos fixos
  para repetição estável no React-PDF, sem recorte arredondado que vaze entre páginas;
- eleva `minPresenceAhead` para 34 pt, mantém rows com `wrap=false` e achata wrappers de fluxo para
  impedir clipping em categorias multipágina;
- atualiza a cobertura automatizada de página, geometrias, wrap, tipografia, header e paginação e
  valida cinco PDFs reais de dois/três veículos, completo/vantagens e stress multipágina.

## 2026-08-23 — Tabela completa do PDF de comparação

- evolui o PDF A4 portrait para uma ficha técnica completa com header fixo, nomes dos veículos,
  categorias, rows, valores e indicação visual de vantagem;
- mantém 540 pt de largura estrutural, com primeira coluna de 300 pt e colunas de 120 pt para dois
  veículos ou 80 pt para três veículos;
- reutiliza `filterComparisonCategories`, `shouldShowAdvantageCheck` e
  `getComparisonValuePresentation`, sem duplicar filtro, comparação ou formatação de presença;
- adiciona redução de fonte por comprimento, label limitado a uma linha, rows indivisíveis e
  proteção de categoria contra orphan por `minPresenceAhead`;
- cobre geometrias, filtro, ordem/referência, header, valores, vantagens, labels longos, quatro
  cenários de dois/três veículos e paginação real com 90 rows.

## 2026-08-23 — Foundation server-side do PDF de comparação

- adiciona `@react-pdf/renderer` 4.6.1 ao app web e uma rota Node em `/comparar/pdf`, com saída A4
  portrait, tema escuro full-page, headers controlados e sem persistência;
- reutiliza `loadComparisonPage` e `filterComparisonCategories`, preservando `vehicles` e
  `highlights=true` sem recalcular vantagens no documento;
- inclui o botão `Gerar PDF`, atualiza o wording visível para `Ver vantagens` e cobre parâmetros,
  URL, view model de dois/três veículos, filtro, documento PDF e respostas HTTP;
- mantém a entrega limitada à foundation: a tabela completa, paginação e header repetido continuam
  fora desta etapa.

## 2026-08-23 — Pausa estratégica do pipeline segmentado da Sprint 10C

- classifica a Sprint 10C como `PAUSED AFTER EXPERIMENTAL SEGMENTED PIPELINE VALIDATION`, sem apagar
  runtime, schemas, artifacts, canonicalizers, reconciliation, Domain Mapping, testes ou feature flag;
- registra que o benchmark real chegou à Unit Extraction, mas não concluiu todas as units nem o
  caminho segmentado real até matching/import E2E;
- mantém `one_shot` como default funcional e declara o pipeline segmentado avançado não bloqueante
  para o MVP;
- reposiciona o roadmap para comparação utilizável, PDF, compartilhamento/link/WhatsApp, usuários,
  convites, histórico e polish mobile; retomada futura começa por baseline e simplification review.

## 2026-08-23 — Reasons seguros para coverage COMPLETE inválido

- adiciona allow-list estática e ordenada dos sete predicados de
  `incompleteDataMarkedComplete` aos diagnostics opt-in da Unit Extraction;
- preserva a mensagem pública curta e não expõe counts, expected values, family names, IDs,
  mensagens de gaps, excerpts ou output do provider;
- mantém invariant, artifact, canonicalizer e prompt v8 inalterados e adiciona regressões isoladas
  dos sete blockers, combinação, COMPLETE válido e propagação segura pelo segmented runtime.

## 2026-08-23 — Bounding de source block excerpt na Unit Extraction

- registra a falha canônica isolada de `unit-0003-table` em `/blocks/2/excerpt: maxLength` e o
  sibling abort de `unit-0005-section`, após Document Map e Unit Plan concluídos;
- preserva `CommercialDocumentExtraction/1`, inclusive `minLength: 1` e `maxLength: 1000`, e limita
  no canonicalizer somente o prefixo literal de `blocks[].excerpt` por Unicode code point;
- sobe o prompt da Unit Extraction de v7 para v8 e exige snippet literal curto, sem resumo,
  reticências, placeholder ou dump de parágrafo/tabela/documento;
- adiciona regressões de projection/transport/reconstruction/canonical validation, fronteiras do
  limite, Unicode, vazio inválido, frozen input, determinismo e preservação de facts/evidence refs.

## 2026-08-23 — Consistência de coverage status na Unit Extraction

- registra que `unit-0005-table` falhou somente em
  `/coverage/status: incompleteDataMarkedComplete` e que `unit-0006-table` foi sibling abort após
  Document Map e Unit Plan concluídos;
- formaliza os sete bloqueadores de `complete` e mantém status/provider semantics separados dos três
  counters reconstruídos pelo servidor;
- confirma que não existe downgrade universal seguro entre `partial` e `ambiguous`; o canonicalizer
  não mascara a contradição e a invariant permanece ativa;
- sobe o prompt da Unit Extraction de v6 para v7, explicita complete/partial/ambiguous, gaps,
  unresolved e proíbe COMPLETE otimista;
- adiciona regressões para todos os blockers, preservação de partial/ambiguous, ausência de promoção,
  multi-unit, frozen input, determinismo e counters server-owned.

## 2026-08-23 — Blank cells da Unit Extraction

- registra a falha canônica real da unit 2 em duas `tables[].rows[].cells[].text: minLength`, seguida
  de sibling abort da unit 1, após Document Map e Unit Plan concluídos;
- confirma que cells são sparse e keyed por `columnId`, sem dependência do índice nem obrigação de
  cobrir todas as columns; blank visual é representado pela ausência dessa cell;
- mantém `text` required/non-nullable com `minLength: 1`, sem trim, fallback, placeholder ou mudança
  de schema, pois merged/inherited/unknown não possuem estados próprios no contrato atual;
- sobe o prompt da Unit Extraction de v5 para v6, orientando omissão de blank, preservação dos demais
  `columnId`, proibição de conteúdo inventado e coverage gap quando material;
- adiciona regressões de wire versus canonical boundary, blank inicial/intermediário/final,
  rowSpan/colSpan não suportados, frozen input e determinismo.

## 2026-08-23 — Required collections do Document Map

- registra a falha real de transport validation por omissão de `documents[0].issuerHints`, uma
  collection required/non-nullable que aceita `[]`;
- sobe o prompt do Document Map de v3 para v4, exige todas as collections required, explicita as
  quatro hint collections e diferencia array vazio legítimo de hint inventado;
- mantém provenance obrigatória para hints presentes e preserva o transport validator sobre o raw
  wire, sem preenchimento automático, alteração de schema, projection, provider ou canonicalizer;
- adiciona inventário testável das required arrays que aceitam `[]` e regressões de issuer vazio,
  omitido, válido com provenance e dangling.

## 2026-08-23 — Diagnóstico seguro de required no Document Map

- registra que o último retry falhou na validação do transport schema com dois campos obrigatórios
  ausentes em `documents[0]`, cujos nomes não eram preservados pelo sanitizer;
- adiciona `missingProperty` opcional aos diagnostics somente para `keyword: required` e somente
  quando o nome pertence às propriedades estáticas do schema;
- mantém descartados os demais params do AJV, incluindo nomes de `additionalProperties`, valores,
  patterns e mensagens, sem alterar schema, projection, validator contract ou prompt;
- cobre sanitizer, runtime segmentado, truncation e identidade entre o schema enviado ao provider e
  o schema compilado pelo transport validator, com smoke externo desligado.

## 2026-08-23 — Materialização e diagnóstico de metadata refs no Document Map

- registra que o último retry passou por Structured Output, wire validation e reconstruction, mas
  falhou na canonicalização com uma `unknown_reference` em metadata hints antes do Unit Plan;
- confirma que title/issuer/competence/validity hints referenciam somente
  `contentBlocks[].contentBlockId` por `sourceBlockIds`, obrigatório e com ao menos um item por hint;
- adiciona o evento opt-in `SEGMENTED_DOCUMENT_MAP_CANONICALIZATION`, limitado a total, categories,
  amostra `{ path, kind, category }` e truncation, sem raw IDs ou conteúdo documental;
- sobe o prompt do Document Map para v3, exige que toda ref possua definition real no mesmo artifact,
  orienta omitir hint sem source real e proíbe placeholders;
- mantém unknown refs estritas e comprova indexação global, cross-kind isolado, same-kind duplicate,
  deep-freeze, determinismo e idempotência sem alterar schema ou canonicalizer.

## 2026-08-23 — Reforço de factIds em relationships da Unit Extraction

- registra que Document Map e Unit Plan passaram no último retry e que a unit 4 falhou somente em
  dois `composition.relationships[*].factIds: minItems`, seguida de sibling abort da unit 5;
- confirma que todas as relationship types exigem ao menos um fact e evidence, enquanto somente
  `APPLIES_TOGETHER`/`MUTUALLY_EXCLUSIVE` exigem dois subjects totais;
- corrige a versão factual anterior do prompt: o runtime efetivo já estava em v4 e continha a regra
  genérica de um fact, mas não dizia explicitamente que groups não substituem esse requisito;
- sobe o prompt segmentado para v5, proíbe `factIds: []`, orienta omitir relações group-only e inclui
  exemplos abstratos válidos/inválidos;
- preserva schema, `minItems`, projection, validator e canonicalizer, sem sanitizar output raw com
  possível intenção semântica;
- adiciona regressões de collection vazia, empty/group-only, fact-only, fact+group e relações
  combinatórias com subjects insuficientes.

## 2026-08-23 — Normalização de back-reference página–seção no Document Map

- registra que o último retry passou por wire validation, reconstruction, ID canonicalization e
  schema canônico, falhando somente em `sections[*].pageIds: missingPageBackReference` antes do Unit
  Plan;
- comprova que `page.sectionIds` e `section.pageIds` são duas projeções do mesmo membership e forma a
  união determinística somente dos pares declarados em ao menos um dos lados;
- reprojeta ambos os lados após canonicalizar referências, eliminando duplicatas e preservando
  dangling refs como falhas `unknown_reference`;
- mantém schema, invariant, transport schema, prompt, planner e etapas posteriores inalterados;
- adiciona regressões do caso causal, sentido inverso, idempotência, deep-freeze, determinismo,
  duplicatas, dangling refs, fixtures sintéticas e runtime segmentado com smoke OFF.

## 2026-08-22 — Coverage determinístico na Unit Extraction

- comprova que `expectedUnitCount`, `completedUnitCount` e `extractedVehicleCount` são projeções
  determinísticas de `coverage.units` e `vehicleIdentities`, embora antes fossem copiados do provider;
- reconstrói os três contadores no canonicalizer sem hardcode unitário e preserva artifacts agregados;
- sobe o prompt segmentado para v4, limita `coverage.units` à unit corrente e usa `0` apenas como
  sentinel de wire para os contadores required que o servidor substitui;
- preserva status complete/partial/ambiguous, gaps e unresolved, incluindo rejeição de completeness
  semanticamente inconsistente; schema, Unit Plan e etapas posteriores permanecem inalterados;
- adiciona regressões de contadores errados, unit-scoped/multi-unit, partial/unresolved, deep-freeze,
  determinismo e runtime segmentado sem chamadas externas.

## 2026-08-22 — Prevenção de placeholders vazios em composition

- confirma no contrato `CommercialDocumentExtraction/1` que `composition.groups` e
  `composition.relationships` podem ser coleções vazias, mas cada group exige ao menos dois
  `memberFactIds` e cada relationship exige ao menos um `factId`;
- sobe somente o prompt da Unit Extraction para v3 e proíbe objetos-placeholder: composição ausente
  usa `groups: []`/`relationships: []`, enquanto objetos reais precisam de facts, scope e evidence
  documentais conforme o contrato;
- adiciona regressões transport/canônicas para coleções vazias, elementos vazios, grupo de um membro,
  composições reais e composição hierárquica cumulative/alternative;
- preserva schema, `minItems`, transport projection/validator, canonicalizer, timeout, Document Map,
  Unit Plan, reconciliation, Domain Mapping e matching; não executa retry/OpenAI nem toca ambientes.

## 2026-08-22 — Alinhamento do Document Map transport validator

- comprova que provider request e AJV local já derivavam da mesma constante de transport schema,
  mas a projection reconhecia somente parte dos prefixos de IDs locais e deixava 20 ocorrências de
  `pattern` para `page`, `section`, `note`, `hint` e `edge` no Document Map wire;
- generaliza a remoção somente para o formato exato de ID server-owned, preservando patterns de
  negócio, `minItems`, `maxItems`, `minimum`, `maximum`, tipos e required no transport;
- faz Unit Extraction validar o response wire bruto antes da reconstruction e remove a reprojeção
  intermediária que podia mascarar propriedades wire ausentes com sentinelas `null`;
- adiciona guards de identidade entre o schema compilado pelo AJV e o enviado ao provider, cobertura
  de IDs model-local, canonicalização posterior, `minItems`, type e required;
- mantém schemas e validators canônicos, canonicalizers, prompt v2 e planner inalterados; não executa
  retry/OpenAI, não escreve em Staging, não cria migration e não toca `Legacy`.

## 2026-08-22 — Defesa de minItems no Document Map transport

- prova localmente que `tables[].headerBlockIds` é required/non-nullable com `minItems: 1`,
  `maxItems: 500` e items string/block tanto no schema canônico quanto na projeção OpenAI;
- refuta a hipótese de null sentinel: a projection não torna array items nullable e a reconstruction
  preserva `['block-x']`, `[null]`, `['block-x', null]` e `[]` sem filtrar ou alterar cardinalidade;
- adiciona validação AJV do raw Document Map transport antes de reconstruction/canonicalization, com
  o mesmo diagnóstico estrutural sanitizado e sem persistir output inválido;
- sobe o prompt do Document Map para v2 e exige header block documental real em toda table; conteúdo
  sem header identificável deve permanecer em content blocks/sections, enquanto continuações usam o
  header original via `inheritedHeaderBlockIds`;
- mantém `minItems: 1`, schemas, canonicalizer e planner inalterados; não executa retry/OpenAI, não
  escreve em Staging, não cria migration e não toca `Legacy`.

## 2026-08-22 — Provenance de evidence e causalidade da Unit Extraction

- reconcilia read-only o Job 45/attempt 8 do batch 117: Document Map e Unit Plan succeeded, zero
  Unit Extraction artifact/row e zero job ativo; a unit 2 falhou com dois `unknownRef` em
  `documents[0].candidates[*].evidence.blockIds`, enquanto a unit 1 foi `ABORTED_SIBLING`;
- comprova que `evidence.blockIds` pertence ao namespace extraction-local e deve resolver contra
  `CommercialDocumentExtraction.blocks[].blockId`, não diretamente contra `Document Map.contentBlocks`;
- inclui os content blocks canônicos primários/context-only no Unit Context e sobe o prompt de Unit
  Extraction para v2: source block usado deve materializar um bloco documental real, reutilizando
  temporariamente o ID canônico do mapa para que definição e refs sejam remapeadas juntas; referências
  soltas, duplicadas e placeholders continuam rejeitados;
- substitui a escolha posicional da primeira falha por prioridade determinística: falhas causais
  vencem `ABORTED_SIBLING`, inclusive com a lista de resultados invertida;
- mantém a dívida existente: resposta que falha na validação canônica não publica artifact nem agrega
  usage/providerRunId; não há reuso cross-job, migration, retry, OpenAI ou alteração de `Legacy`.

## 2026-08-22 — Diagnóstico e boundary de IDs da primeira Unit Extraction real

- reconcilia read-only o Job 44/attempt 7 do batch 117: Document Map e Unit Plan succeeded, plano de
  18 units, zero Unit Extraction artifact/row e zero job ativo, sem recovery ou escrita remota;
- corrige a classificação de abortos concorrentes para que uma chamada interrompida após fatal de
  sibling seja `ABORTED_SIBLING`, mesmo quando o provider converte `AbortSignal` em
  `PROVIDER_TIMEOUT`; unit timer, total deadline e timeout espontâneo continuam distintos;
- mantém todos os patterns canônicos e transfere IDs locais model-owned para o canonicalizer antes da
  validação canônica final; somente a projeção transport deixa de exigir IDs server-owned;
- adiciona diagnóstico opt-in por unit e fase, limitado a `{ path, keyword, category }`, contagens e
  truncation, sem output, valores comerciais, evidence, raw IDs, PDF ou provider body;
- registra que artifacts bem-sucedidos e usage/providerRunId ainda são publicados/agregados somente
  após o orchestrator inteiro retornar sem falha; retry granular dessa perda permanece futuro;
- não altera o timeout de 120 s, não executa OpenAI/retry, não cria migration e não toca `Legacy`.

## 2026-08-22 — Canonicalização server-owned de IDs do Document Map

- registra que o retry diagnóstico revelou 358/358 violações AJV `pattern`, sem falhas estruturais,
  referenciais, semânticas, de invariantes ou de unicidade;
- adiciona canonicalizer puro que substitui IDs locais do modelo por IDs ordinais server-owned nos
  namespaces document/page/block/section/table/note/hint/edge e remapeia todas as referências;
- deriva document identity do ordinal da source fornecido pelo runtime, rejeita duplicidade same-kind,
  definição ausente, referência desconhecida e source mismatch com erro seguro sem raw IDs;
- integra exclusivamente entre reconstruction e validação canônica do Document Map; schemas,
  patterns, prompt, Unit Extraction, Merge e stages posteriores permanecem inalterados;
- cobre failure shape com IDs fora do pattern, integridade referencial, cross-kind, deep freeze,
  determinismo, idempotência e fixtures Geely/GWM/Fiat/VW, sem retry ou chamada externa.

## 2026-08-22 — Diagnóstico seguro da validação canônica do Document Map

- adiciona erro estruturado `COMMERCIAL_DOCUMENT_MAP_INVALID` com total real, amostra limitada a 30,
  paths, keywords e categorias, sem values, params AJV, body ou output bruto;
- corrige a reconstrução transport→canonical para usar o schema e preservar `null` canônico em campo
  required/nullable, removendo somente sentinelas `null` de opcionais não-nullable;
- adiciona observabilidade local opt-in `SEGMENTED_DOCUMENT_MAP_VALIDATION`, sem persistência, com
  contagens completas por keyword/categoria e amostra estrutural sanitizada;
- prova round-trip local Geely/GWM/Fiat/VW, arrays/objetos aninhados, oneOf→anyOf, duplicidade wire,
  IDs, referências, page range e additional properties, sem OpenAI, Staging ou migration;
- esclarece que as “100 violações” do attempt 5 eram o teto de amostragem do validator anterior e não
  evidência de exatamente 100 falhas.

## 2026-08-21 — Checkpoint da Sprint 10C.4D

- registra os cinco attempts reais do batch 117, preservados como histórico sem recovery;
- confirma que o attempt 5 passou por upload, `response_create`, Structured Output e reconstrução,
  falhando na validação canônica do Document Map com 100 violações;
- classifica o smoke como `SEGMENTED SMOKE TECHNICAL FAIL` em
  `DOCUMENT_MAP_CANONICAL_VALIDATION`, antes do Unit Plan;
- confirma zero rows, artifacts, dependencies, promotion, providerRunId e usage persistidos;
- adia explicitamente a investigação para `DIAGNOSE DOCUMENT MAP CANONICAL VALIDATION FAILURE`.

## 2026-08-21 — Projeção OpenAI dos schemas segmentados

- passa Document Map e Unit Extraction pela primitive compartilhada de projeção Structured Outputs;
- reconstrói opcionais nullable do wire antes dos validadores canônicos originais;
- remove do transporte keywords incompatíveis, incluindo `uniqueItems`, sem alterar os schemas core;
- cobre scan recursivo, strict objects, determinismo, imutabilidade e rejeição canônica de duplicatas.

## 2026-08-21 — Observabilidade segura do structured provider

- reutiliza no provider segmentado a classificação e sanitização de erros do provider one-shot;
- distingue auth, rate limit, timeout, request inválido, upload, recusa, output inválido, cleanup e
  falha desconhecida, com stages `file_upload`, `response_create`, `response_parse` e `cleanup`;
- adiciona diagnostics opt-in com contexto seguro de `document_map`/`unit_extraction`, sem body,
  headers, URLs, file IDs ou conteúdo comercial;
- preserva request, schema, prompt e modelo; o Job 40/attempt 3 permanece falha histórica sem retry.

## 2026-08-21 — Fail-safe do structured provider segmentado

- remove a seleção implícita de fake no structured provider e exige configuração explícita no modo
  segmentado;
- resolve o provider antes de autorização, acesso a repositório ou criação de job;
- restringe fake à injeção explícita fora de produção e exige `openai` no smoke segmentado real;
- preserva o one-shot e o Job 39/attempt 2 como falha histórica, sem retry ou chamada OpenAI.

## 2026-08-21 — Correção de resolução do período segmentado

- remove a exigência antecipada de `batch.competence` da entrada do runtime segmentado;
- preserva candidatos documentais de competência e validade por merge e semantic reconciliation;
- resolve deterministicamente o período explícito imediatamente antes do Domain Mapping, recusando
  ausência, ambiguidade e incompatibilidade batch/documento sem fabricar datas;
- aceita estaticamente o lifecycle `failed/failed` do batch/documento para retry oficial do harness;
- mantém o Job 38 como tentativa histórica falha, com zero chamadas OpenAI e sem novo smoke.

## 2026-08-21 — Sprint 10C.4C Runtime Orchestration

- integrou o pipeline segmentado ao `processAdminImportBatch` por opt-in explícito, preservando
  `one_shot` como default;
- conectou Document Map, Unit Plan, unit extraction, artifacts, merge, semantic reconciliation e
  domain mapping ao boundary canônico e ao matching/finalização existentes;
- adicionou source-session reuse, replay por artifact, usage agregado e factory server-only de
  structured provider com fake proibido em produção;
- validou localmente um E2E fake unit-aware com quatro MMVs e zero promotion;
- nenhuma chamada OpenAI, migration ou acesso remoto foi realizado.

## 2026-08-20 — Artifact Persistence & Security da Sprint 10C.4B

- Adicionada migration incremental local com manifest Postgres, junction DAG, bucket JSON privado,
  lifecycle imutável, retry/supersession, idempotência e audit snapshots sem body.
- Adicionados RPCs reserve/start/succeed/fail e attach-dependencies hardened por claim, lock,
  `SECURITY DEFINER`, `search_path = ''`, RLS sem policies e grants exclusivos de `service_role`.
- Adicionados adapters server-only de manifest/Storage com canonical bytes, read-back, SHA-256/tamanho
  e resultado de orphan observável; não há cleanup ou deletion automática.
- Runtime segmentado, one-shot, matching, Policies/Offers, promotion, remotos, Legacy e lockfile
  permanecem inalterados. Próximo marco planejado: 10C.4C, ainda não ativo.
- Gates locais concluídos com reset integral, pgTAP 023 em 43/43 e catálogo/RLS/grants/bucket
  auditados. A suíte completa passou 691/693; as duas falhas restantes são baseline comprovado do
  teste histórico 016 por SHA-256 de fixture duplicado antes da 10C.4B.

## 2026-08-20 — Lifecycle & Artifacts da Sprint 10C.4A

- Adicionado `SegmentedImportArtifactManifest/1` com stages/status centralizados, versões separadas,
  correlation, lineage, dependências e metadata de provider allow-listed.
- Implementados canonical JSON + SHA-256, idempotency/artifact IDs determinísticos, path Storage
  server-owned, lifecycle terminal imutável, DAG validator e resolução de latest succeeded.
- Adicionados ports de manifest/Storage/audit e protocolo puro de publicação com verificação do body,
  compensação failed e orphan observável; 41 testes dirigidos cobrem lifecycle, replay, segurança e
  falhas DB/Storage.
- Aprovado Storage privado + manifest DB como alvo, sem migration nesta etapa. Runtime one-shot,
  registry, Prompt v4, matching, persistência/promotion, remotos, Legacy e lockfile não mudaram.

## 2026-08-20 — Domain Mapping da Sprint 10C.3E

- Adicionado `CommercialDocumentDomainMappingResult/1` e mapper puro para materializar rows
  `commercial-letter/mmv-payload/1` a partir da Semantic Reconciliation.
- Implementados mapping Fact→MSRP/Policy/applicability, Policy dedupe/IDs locais, composition
  cumulativa/alternativa aninhada, integrity Offer→Policy, issues e coverage bidirecional.
- Enriquecidos o resultado semântico e provenance somente com snapshots/localizadores documentais já
  existentes, sem nova interpretação; adicionadas fixtures 4/13/20/100 e validação canônica.
- Mantidas zero integração runtime, migration, matching, persistência, provider/OpenAI, chamada
  externa, promoção ou alteração de Legacy/lockfile.

## 2026-08-20 — Semantic Reconciliation da Sprint 10C.3D

- Adicionado `SemanticallyReconciledCommercialDocument/1` com documentary rules, recipients,
  aplicabilidade bidirecional, coverage, conflicts resolvidos/não resolvidos e semantic issues.
- Implementadas propagation e exclusions determinísticas para DOCUMENT, BRAND_LINE, MODEL,
  VERSION_SET, VEHICLE, CHANNEL e GROUP usando indexes exatos, sem fuzzy matching ou IA.
- Adicionadas directives documentais explícitas para aliases, notes/context e precedência
  `REPLACES|CORRECTS|SUPPLEMENTS`; validity disjunta não produz conflito.
- Cobertos 29 cenários sintéticos, incluindo general rules para 4/20/100 identities, channels,
  alternatives/cumulative, errata, determinismo, imutabilidade e ausência de domínio final.
- Mantidas zero integração runtime, migration, persistência, chamada externa ou alteração de Legacy.

## 2026-08-20 — Merge/Reconciliation Foundation da Sprint 10C.3D-A

- Adicionados contrato TypeScript versionado e primitive pura para reconciliar DocumentMap,
  UnitPlan e N `CommercialDocumentExtraction/1` sem integração runtime.
- Implementados dedupe exato com provenance completa, conflitos explícitos de identity/fact/scope,
  remapeamento estrutural de scopes/composition, issues seguros e coverage de units/partitions.
- Garantidos IDs/ordem determinísticos, serialização byte-equivalente e imutabilidade; adicionadas
  fixtures dirigidas de 1/4/20/100 identities, multi-channel, composition, partitions e falhas.
- Documentada a separação entre 10C.3D-A determinística e 10C.3D-B semântica. Nenhuma migration,
  chamada externa, Product/Policy/Offer, persistência ou ativação runtime foi adicionada.

## 2026-08-16 — Segmented Extraction da Sprint 10C.3C

- Adicionados provider/source session genéricos para Structured Outputs, com upload único por
  documento, reuse entre units, `store:false`, usage por response e cleanup após convergência.
- Implementados contexto/prompt brand-agnostic por unit, projeção strict com round-trip,
  canonicalização determinística server-owned e validação canônica de cada artifact.
- Adicionado scheduler com concorrência limitada, deadline por unit/total, ordem lógica, stop
  scheduling, abort de siblings, erros sanitizados e resultado operacional retryable em memória.
- Cobertas fixtures sintéticas 4/13/100/20, partitions, contexto, relações, falhas, determinismo,
  source reuse e cleanup. Runtime one-shot, Supabase, migrations, remotos e Legacy não mudaram;
  nenhuma chamada de modelo foi executada.

## 2026-08-16 — Document Map da Sprint 10C.3B

- Implementados `CommercialDocumentMap/1` e `CommercialExtractionUnitPlan/1`, com types estruturais,
  JSON Schemas Draft 2020-12 strict e validators puros de limites, ownership, referências,
  continuações e coverage.
- Adicionado planner determinístico server-owned com prioridade por tabela/seção/família/canal,
  fallback limitado, partitions de tabela lógica, headers/notas como context-only e overlap
  rastreável.
- Adicionadas fixtures sintéticas Geely/GWM/Fiat/Volvo/VW-like e testes de tabela multipágina,
  13/13 rows estimadas, regra geral posterior, 12 famílias/100 combinações, canais, volume,
  determinismo e zero órfãos.
- Schema, validator e planner ficaram fora do barrel raiz/Edge; somente types puros foram exportados.
  Runtime, providers, Supabase, RPCs, migrations, remotos e Legacy não mudaram; nenhum batch ou
  chamada de modelo foi executado.

## 2026-08-16 — Contrato intermediário da Sprint 10C.3A

- Implementado no core o contrato provider-agnostic `CommercialDocumentExtraction/1`, com types e
  JSON Schema Draft 2020-12 strict para documents, blocks, tables, identities, facts, scopes,
  composição e coverage.
- Adicionado validator puro para limites de payload, páginas/anos/valores, IDs locais, referências,
  continuação de tabelas, scopes, grupos/relações e consistência de coverage.
- Adicionadas fixtures sintéticas Geely-like, GWM-like 13/13, Fiat-like de doze famílias/cem
  identities e Volvo-like por canal, além de testes positivos, negativos e de boundary.
- Documentadas invariantes, limites, autoridade server-owned de IDs e separação do payload canônico.
  Runtime, providers, adapter Supabase, jobs, RPCs, migrations, Staging, Production e Legacy não foram
  alterados; nenhuma OpenAI, batch ou chamada externa foi executada.
- Marcada 10C.3A como implementada; a próxima etapa permanece 10C.3B — Document Map.

## 2026-08-14 — Spike de extração intermediária da Sprint 10C.3

- Consolidado o A/B Geely v4: precision, MMVs/MSRP, período, E/OU e integridade preservados, mas a
  broad-rule propagation ainda não fechou e confidence continuou alta; tuning one-shot foi pausado.
- Documentada a decisão por pipeline segmentado em duas camadas: document map/extraction units,
  intermediate facts, merge/reconciliation e somente então domain mapping para o contrato canônico.
- Proposto `CommercialDocumentExtraction/1` conceitual, com blocos, tabelas, identities, fatos,
  relações, scope, coverage e evidence, sem autoridade de Product/Policy/Offer/promoção.
- Definidos provider genérico, orchestration/plugin boundaries, artifacts JSON privados, retry por
  stage/unit, human review e rollout 10C.3A–F. Runtime, schemas, migrations e remotos não mudaram.

## 2026-08-14 — Prompt v4 estático da Sprint 10C.2

- Consolidado o A/B real Geely v3: 4/4 MMVs e MSRP, período e E/OU corretos, zero false positive
  material, recuperação substancial de Policies, Offers e evidence, mas permanência de
  underpropagation de uma regra documental ampla para duas rows abrangidas.
- Preservados Prompts v1/v2/v3 e ativado o v4 com `RULE INVENTORY / SCOPE LEDGER`, reconciliação
  bidirecional row-centric/rule-centric, exceptions first, propagação independente de proximidade,
  cobertura cumulativa de alternativas e gate de confidence por completude de regras.
- Provider atualizado para `openai/4`; schemas `CommercialLetterExtraction/1` e
  `commercial-letter/mmv-payload/1`, matching e ownership server-side permanecem inalterados.
- Fixtures sintéticas cobrem escopos DOCUMENT/MODEL, exceção explícita, Policy compartilhada,
  alternativas, coverage issue e a fronteira do gate HIGH. Nenhuma OpenAI ou escrita remota ocorreu;
  v4 ainda aguarda A/B autorizado.

## 2026-08-14 — Prompt v3 estático da Sprint 10C.2

- Preservados Prompts v1/v2 e ativado o v3 com inventários documental/MMV, enumeração exaustiva de
  tabelas, PY/MY separados, Policy-first, integridade Offer→Policy, coverage quantitativa/familiar,
  canais, contexto multipágina, preços, E/OU e confidence orientada a completeness.
- Provider semântico atualizado de `openai/2` para `openai/3`; schemas transport/canônico continuam
  v1 e toda autoridade de matching/promoção permanece server-side.
- Testes estáticos cobrem as regras do prompt e fixtures provam 20/100 MMVs, Policies compartilhadas,
  canais, anos separados, referências válidas e REVIEW existente. Limite >100 e pressão de output
  foram registrados como arquitetura futura; nenhuma chamada OpenAI ou escrita remota foi feita.

## 2026-08-14 — Integridade referencial Policy/Offer da Sprint 10C.2

- Auditado localmente o `unknownPolicy` do Volvo batch 113/Job 35: transport, parsing,
  reconstrução e sanitização preservam literalmente os client IDs e não removem nem deduplicam
  Policies. A inconsistência, portanto, já estava no output do provider e foi corretamente recusada
  antes do matching.
- Mantida a rejeição canônica para Offers parcial ou totalmente órfãs, sem placeholder, associação
  fuzzy ou descarte silencioso. Diagnóstico seguro agora expõe somente contagens, paths afetados e
  remappings (zero enquanto não existir transformação determinística de Policies).
- Adicionados 15 cenários sintéticos de integridade referencial. Prompt v2, schemas e provider não
  mudaram; nenhum retry, chamada OpenAI/Supabase, migration ou efeito comercial foi realizado.

## 2026-08-14 — Hardening do matching em volume da Sprint 10C.2

- Corrigido o fan-out sem limite do matching pós-provider: até 100 rows agora têm chaves MMV
  normalizadas e deduplicadas, processadas em chunks dirigidos de 10, sem full catalogue scan nem
  expressão textual `.or()`.
- Chaves com ano ausente ou não canônico não enviam valores inválidos às colunas `smallint` e não
  são elegíveis a confirmação por business key; fallback por tokens continua somente `suggested`.
- Adicionado diagnóstico local/test sanitizado para operação, volume, chunk, filtro, status e code
  PostgREST, mantendo genérico o erro persistido. Fixtures cobrem 100 MMVs, dedupe, caracteres
  especiais, anos opcionais e falha atômica de chunk. Nenhum provider ou remoto foi executado.

## 2026-08-14 — Lifecycle de timeout da Sprint 10C.2

- Substituído o timeout de negócio implícito do Vitest por deadline server-side configurável no
  OpenAIExtractionProvider, com AbortSignal, erro seguro `PROVIDER_TIMEOUT`, cleanup em `finally` e
  fail RPC atômica; lease e harness agora têm margem superior ao timeout funcional.
- Registrado o benchmark congelado: GWM/Job 31 sucedeu com 1/13 MMVs nominais; Fiat/Job 32 excedeu
  180 s; Volvo/VW não foram executados. O Job 32 foi recuperado pelo reclaim oficial e finalizado
  pela fail RPC como `PROVIDER_TIMEOUT`, com batch/documento `failed`, zero rows e hashes comerciais
  inalterados. Prompt v2, schemas, matching e FakeProvider foram preservados.
- Consolidado o resultado Geely v2: o retry oficial Job 30 sucedeu com 46.290 tokens e quatro rows,
  apresentou melhora parcial de cobertura e confidence 92–94, mas permaneceu todo `unmatched` e não
  encerrou a validação semântica. Prompt v3 não foi criado.

## 2026-08-13 — Sprint 10C.2 OpenAI extraction provider

- Corrigido localmente o blocker do Job 29 sem nova chamada OpenAI: toda confidence fornecida pelo
  provider conserva somente o score; o servidor deriva `high` (90–100), `medium` (70–89) ou `low`
  (0–69) antes da validação canônica. Band do provider deixou de ser autoritativa tanto no overall
  quanto nos metadados de campo; score inválido continua recusado.
- Prompt/provider permanecem v2 e os schemas canônico/transport não mudaram. A preservação de
  provider run/usage em falha pós-provider foi documentada para migration/RPC separada, sem update
  direto não atômico.
- Corrigido o reenvio confirmado de PDF já usado em outro dossiê: após a Server Action, o input
  oculto agora é reidratado com o `File` mantido no estado e preserva o role pareado pelo ID estável.
  A detecção por SHA-256, a confirmação explícita e a idempotência por submissão permanecem ativas;
  nenhuma migration ou chamada OpenAI foi realizada.
- Preparado localmente o Prompt/provider v2, sem chamada OpenAI: escopo documental explícito,
  coverage matrix por MMV, segunda passagem de reconciliação, herança de benefícios gerais em
  alternativas, contexto de tabelas, completeness em confidence/REVIEW e evidence de escopo.
- Preservado o Prompt v1 como baseline reproduzível e versionado o provider ativo como `2`, sem
  alterar `CommercialLetterExtraction/1`, transport schema, matching ou autoridade server-owned.
- Documentado o baseline real Geely v1: 43.804 tokens, ~US$ 0,285, quatro rows, 4/4 MMVs/MSRP,
  precision observada alta e nenhum false positive observado; recall incompleto em condições do
  EX2 MAX e EX5 PRO/MAX e confidence 96–98 sem penalização. A Sprint continua não validada.
- O segundo probe opt-in, ainda sem PDF, Files API ou Supabase, confirmou que a Responses API aceita
  o transport schema após a tipagem explícita de `enum`/`const`. O batch real não foi executado.
- Um probe opt-in sem PDF nem Supabase isolou a rejeição remanescente em
  `properties.timezone`: schemas `enum`/`const` sem `type` explícito. A derivação agora declara
  `type: string` para esses casos comprovadamente textuais e o auditor cobre os limites globais
  oficiais e cada branch de `anyOf`; nenhuma segunda chamada foi feita.
- Corrigida definitivamente a derivação Structured Outputs: `$defs` alcançáveis ficam na raiz,
  todos os `$ref` são validados, opcionais usam nullable no wire e keywords fora da allowlist são
  removidas apenas do transporte. Um auditor fail-fast e testes negativos impedem regressão antes
  de qualquer chamada externa.
- Diagnóstico opt-in de `invalid_json_schema` inclui somente `param` e mensagem curta sanitizada,
  sem body, headers, request, credenciais, URLs ou payloads.
- Diagnosticado o primeiro smoke real: o schema de transporte strict continha `oneOf` e
  propriedades opcionais incompatíveis com o subconjunto da Responses API. O schema canônico não
  mudou; a derivação para Structured Outputs agora usa `anyOf` e requer todas as propriedades.
- O provider passou a classificar 403 como auth e 400/422 como `PROVIDER_REQUEST_INVALID`, com
  diagnóstico local opt-in por etapa sem bodies, headers, credenciais ou payloads.

- Adicionado provider OpenAI server-only opt-in sobre Responses API, PDF nativo temporário,
  Structured Outputs strict, validação local, reconstrução server-owned, cleanup e erros seguros.
- Adicionados testes sem custo e smoke real separado com gates de Staging; nenhuma migration,
  promoção ou mudança em `Legacy` foi realizada.
- Adicionados `openai@6.49.0` (fixado e compatível com Node 20) e Ajv ao pacote web.

## 2026-08-12 — Sprint 10C: fundação do processamento

- Adicionado lifecycle auditável de jobs, claim concorrente, retry seguro e finalização atômica das rows.
- Adicionados contrato/registry de provider, provider fake determinístico, plugin de cartas comerciais e matching conservador de Product.
- Adicionada ação administrativa mínima de processamento e documentação operacional/de segurança.
- Hardening pré-Staging: JSON Schema executado com invariantes complementares, campos server-owned reconstruídos, lease/reclaim, locks de batch, auditoria ponta a ponta, limites de payload, matching direcionado, filename invariance e 34 assertions pgTAP.
- Staging validado funcionalmente em `shfsjyjxmgwnlexmdkcs` com o application flow, adapters, Storage, RPCs e FakeProvider reais: happy path, replay, retry, reclaim, concorrência, matching exact/suggested/unmatched, invariância de filename, campos server-owned, rejeição canônica e limites passaram sem efeito comercial. A ausência de pgTAP remoto foi compensada por 648/648 assertions locais e smokes remotos explícitos.
- Provider real permanece PENDENTE; a Sprint 10C não promove preços, Policies ou Offers automaticamente.

## 2026-08-11 — Sprint 10B: correção final do fluxo manual

- Removidos `encType` explícitos dos formulários ligados a Server Actions, deixando React/Next
  definirem método e codificação do `FormData`.
- A seleção de PDFs passou a ser cumulativa para seletor e drag-and-drop, preservando ordem e papel
  por documento, sincronizando `input.files` e informando duplicatas locais e excesso do limite.
- O operador não informa mais título: o servidor gera um identificador operacional neutro no fuso
  `America/Sao_Paulo`, sem inferir dados comerciais ou usar filename como fonte semântica.
- `competence` virou hint opcional do plugin `commercial_letters`. A coluna e o constraint existentes
  já aceitavam `NULL`; uma migration altera somente a validação da RPC, preservando batches
  históricos e evitando competência artificial.
- A migration foi aplicada exclusivamente ao Staging `shfsjyjxmgwnlexmdkcs` (versão remota
  `20260811232647`). O pgTAP relevante passou com 36/36 assertions e rollback sem batches/objetos
  residuais. Produção e `Legacy` permaneceram intocados.
- Corrigido o blocker de transporte dos uploads: Server Actions e middleware do Next.js usam teto
  centralizado de 64 MiB, enquanto UI e application layer limitam os arquivos de uma submissão a
  60 MiB para reservar overhead multipart. O limite de 32 MiB por PDF permanece inalterado.
- Corrigida a persistência do papel documental: arquivo e `documentRole` agora compartilham um
  identificador estável no `FormData`, eliminando o pareamento frágil entre dois arrays por índice.
  Pares ausentes ou duplicados falham explicitamente, sem fallback silencioso de papel.
- Sprint 10C não foi iniciada. A Sprint 10B continua pendente do teste manual final com dois PDFs.

## 2026-08-11 — validação de retomada da Sprint 10B

- Protegido o corpus local de pesquisa com `/data/research/` no `.gitignore`; 167 PDFs reais foram
  inventariados localmente sem alteração de nomes ou bytes e sem envio em massa.
- Executados no Compra Car Staging (`shfsjyjxmgwnlexmdkcs`) os smokes controlados de upload,
  duplicidade no mesmo dossiê e entre dossiês, signed URL, ausência de acesso público, expiração,
  compensação de Storage e reconciliação de órfãos.
- O estado final do Staging contém seis documentos de smoke reconciliados com seis objetos, sem
  órfãos, documentos ausentes ou resíduo da compensação.
- O pgTAP local do Import Engine passou com 34/34 assertions; a suíte SQL completa executou 611
  assertions e teve uma única falha textual preexistente sensível ao checkout CRLF, fora da 10B.
- Lint, typecheck, build e testes focados do Import Engine passaram. A falha web e o format check
  global foram classificados como baseline preexistente e não bloqueante.
- Corrigido mojibake localizado nas mensagens runtime do fluxo 10B de adicionar documentos, sem
  alterar contratos ou comportamento.

## 2026-08-02 — Sprint 10B: fundação do Import Engine

- Formalizado o Import Engine no ADR-013, com core independente, plugin `commercial_letters`, batch
  como dossiê, documentos físicos próprios e payload normalizado como boundary futura.
- Criada `pricing_import_documents` e campos explícitos de plugin/dossiê no batch, preservando
  colunas e registros históricos sem backfill artificial.
- Adicionado bucket privado `import-engine-documents`, upload administrativo de múltiplos PDFs,
  SHA-256 dos bytes, limites de 20 arquivos/32 MiB, detecção de duplicidade, idempotência e
  compensação de objetos em falha.
- Criadas RPCs server-only para criar dossiê, adicionar documentos, alterar papel, rejeitar e
  arquivar, com ator, correlation ID, CAS, lifecycle e auditoria append-only.
- Adicionadas listagem, criação, detalhe e inclusão posterior em `/admin/imports`, com signed URLs de
  curta duração e sem progresso/processamento artificial.
- Nenhum provider externo, extração, row por MMV, review ou promoção foi implementado. Produção e
  `Legacy` permaneceram intocados.
- Uma migration separada restaurou os ramos históricos financeiro e de Offer em
  `prevent_terminal_pricing_migration_rule_change`, isolando acessos a colunas por tabela. A suíte
  pgTAP local passou com 611 testes.
- As três migrations novas foram aplicadas somente ao Staging. A validação remota ficou pendente
  porque o conector administrativo atingiu o limite de uso antes do primeiro teste/smoke; nenhum
  artefato temporário chegou a ser criado.

## 2026-08-01 — Sprint 9H.5: encerramento do workspace comercial

- Preços persistidos como `published` passam a exibir o badge visual “Expirado” somente quando
  `ends_on` é anterior à data operacional de `America/Sao_Paulo`; lifecycle e status armazenado não
  mudaram.
- O falso erro após publicação foi corrigido no adapter: a RPC retorna a linha física sem o join de
  Product, portanto a relação agora é carregada e validada antes da mutação e reutilizada no
  mapeamento do retorno. Sucesso de publicação também fica separado de falha posterior de refresh.
- O modal de MSRP reutiliza `formatPtBrMoneyInput` e `ptBrMoneyCaretPosition`, preservando máscara
  pt-BR na digitação e decimal canônico no servidor. Formulários administrativos em escopo
  desativam autofill nos campos monetários, numéricos e de descrição.
- O cabeçalho mantém os três cards com altura/padding comuns; Competência, modo especial e descrição
  do período ocupam linhas independentes, sem deslocar o seletor.
- Auditoria somente leitura no Staging confirmou que o VW Taos (Product 617) possui apenas o preço
  #29, publicado desde 01/08/2026, aberto, `lock_version=2`, sem duplicidade ou sobreposição e com
  evento de publicação preservado. Haval #19/#24 confirmou a fronteira Expirado/Publicado.
- Nenhuma migration, RPC, enum, trigger, RLS ou regra temporal foi alterada. Produção e `Legacy`
  permaneceram intocados.

## 2026-08-01 — Sprint 9H.4: polish final do workspace comercial

- O período especial mantém Policies inalteradas atravessando o intervalo e cria linhas somente para
  substituições/adições. A sucessora referencia a predecessora e as Offers trocam o membership pelo
  `policyClientRowId`; a RPC 9H.2 encerra a predecessora em D−1 antes de criar a sucessora em D.
- A matriz de Offers publica suas seleções locais para o workspace. Checkboxes de Offers existentes
  ou novas recalculam imediatamente total, uso e disponibilidade das Policies, sem save ou refresh.
- O modal oficial de MSRP ganhou “Publicar agora”: cria o draft, reutiliza o ID/lock retornado e chama
  a publicação individual existente. Após sucesso, o refresh local atualiza cabeçalho e workspace.
- O cabeçalho passou à proporção aproximada 55/25/20; a coluna redundante de veículo saiu do grid
  fixado pelo workspace; ações foram alinhadas e a matriz de Offers foi compactada para desktop.
- Nenhuma migration, RPC, trigger, regra de lifecycle, RLS, auditoria ou contrato público foi
  alterado. Produção e `Legacy` permaneceram intocados.

## 2026-08-01 — Sprint 9H.3: operação mensal definitiva de Policies e Offers

- Corrigida a cópia Agosto→Setembro: cada linha local preserva o ID da Policy de origem e as Offers
  resolvem memberships por `policyClientRowId`. Um vínculo expirado sem sucessora bloqueia o save;
  não existe mais fallback silencioso para `policyId` do mês anterior.
- O loader completa Policies referenciadas por Offers mesmo quando o limite de histórico não as
  trouxe, eliminando joins parciais entre consultas paginadas independentes.
- O grid ganhou Rebate monetário opcional, persistido em `dealer_rebate_amount` com proveniência
  `manual`, limitado ao benefício do cliente e excluído do total/preço transacional.
- Adicionado `invoice_discount`/Desconto NF como Policy de valor fixo, combinável e publicável.
- Valores copiados entram no estado em pt-BR; descrição virou modal compacto; remoção usa botão
  circular acessível; o cabeçalho desktop usa proporção 50/30/20.
- Quando falta MSRP aplicável, “Adicionar preço” abre o formulário oficial de preço público em
  modal e cria somente draft pelo fluxo existente, sem INSERT direto.
- Migration canônica `20260801202216` aplicada somente ao Staging. O cenário real do Product 616 foi
  validado de forma reversível: três Policies e duas Offers de setembro foram criadas com
  memberships exclusivamente de setembro; Rebate não alterou os totais.
- Produção e `Legacy` não foram tocados. Nenhum commit ou push foi realizado.

## 2026-08-01 — Sprint 9H.2: período comercial e rollover atômico de Policies/Offers

- O workspace agora deriva um período mensal completo ou um intervalo especial interno à
  competência, com cabeçalho compacto em três colunas e sem vigência editável por linha.
- Na ausência de dados do período, Policies e Offers vigentes em D−1 são copiadas somente para o
  estado local. O salvamento cria exclusivamente novos drafts com o intervalo exato.
- Criada a RPC `create_commercial_period_draft`, exclusiva de `service_role`, que fecha
  predecessoras esperadas e cria sucessoras de Policy/Offer numa transação com advisory lock,
  optimistic locking, ator, correlation ID e auditoria append-only.
- A exceção terminal de Offer `published` permite somente `valid_to = period_start - 1` dentro da
  nova RPC. Status, memberships e identidade econômica permanecem imutáveis; Offer `archived` e
  fechamento mensal retroativo de publicada são rejeitados.
- Publicação continua individual. Não foi criado comando de publicar período nem entidade/tabela de
  competência.
- A migration `20260801190935` foi aplicada apenas ao Staging. A validação SQL reversível confirmou
  D−1, intervalo exato, status/memberships, snapshots, concorrência e rollback sem deixar resíduo.
- A limpeza aprovada foi executada por script transacional Staging-only, sem migration e sem
  `TRUNCATE CASCADE`: 25 Policies, 14 Offers, 25 memberships, 6 batches/16 rows/16 outputs de Policy
  e 37 auditorias correspondentes foram removidos. Permaneceram 10 Products, 17 preços, 1 parameter
  set, 4 batches/8 rows/8 outputs de preço e suas 23 auditorias protegidas; triggers retornaram a
  `origin`.
- Produção e `Legacy` não foram tocados. Nenhum commit ou push foi realizado.

## 2026-08-01 — Sprint 9H.1: diagnóstico do rollover e refinamento da operação mensal

- Reproduzido no Staging, em transação revertida, o rollover da Taxa do Product 616 em setembro:
  o SQLSTATE `55000` protege as Offers não arquivadas #26 e #28 que usam a Policy #66.
- A falha de dependência agora preserva o lote editado, destaca a linha e informa Offers relacionadas
  e correlation ID, sem arquivar, encerrar ou substituir Offers automaticamente.
- A prévia instantânea voltou a usar o Product fixado pelo workspace e o mesmo domínio da
  submissão para Taxa, IPVA, Seguro, Emplacamento e valores fixos, sem persistência.
- O cabeçalho passou a uma grade 2×2 com Product, competência N−6/N+6, data-base e MSRP; Offers
  existentes e novas compartilham uma única matriz, com memberships persistidos, edição de drafts,
  detalhes acessíveis, archive explícito e estados published/archived somente leitura.
- Nenhuma migration ou RPC nova foi criada nesta etapa; Produção e `Legacy` não foram tocados.

## 2026-08-01 — Sprint 9H: operação mensal e rollover temporal de Policies

- Adicionada competência mensal persistida na URL, data-base única do lote e leitura por interseção
  temporal com histórico anterior recolhido e limitado.
- A matriz de Offers passa a receber somente Policies vigentes na data-base; preço público aplicável
  aparece como referência somente leitura.
- Criada RPC transacional de lote com rollover por Product + tipo, controle otimista, rejeição de
  futuro/ambiguidade, proteção de Offers não arquivadas e auditoria correlacionada.
- A imutabilidade de Policy publicada ganhou exceção mínima e autenticada apenas para `ends_on`
  durante o rollover. Archive, memberships e Offers históricas permanecem inalterados.
- Adicionados testes de contexto mensal e pgTAP 019 para timeline, rollback, auditoria, Offers e
  imutabilidade. A migration foi aplicada exclusivamente ao Staging; Produção permaneceu intacta.

## 2026-07-31 — Sprint 9G.1: estabilização da UX e dataset de Staging

- Corrigido o update do dirty state durante render: `onDirty` agora ocorre no evento antes do
  updater funcional local, sem atualizar o workspace durante a renderização do grid.
- Linhas auxiliares completamente vazias são removidas do payload; linhas parciais continuam
  validadas. Após sucesso, Policies e Offers são relidos via `router.refresh()` e os formulários
  transitórios são reconstruídos para o Product selecionado.
- Labels administrativos usam Taxa e Voucher sem alterar identifiers nem títulos persistidos.
- Topbar, header contextual e headers de tabela usam tokens compartilhados e offsets sticky
  acumulados, com wrappers desktop sem ancestral de overflow vertical concorrente.
- O script idempotente `scripts/staging/07-expand-admin-dataset.sql` ampliou exclusivamente o
  Staging `shfsjyjxmgwnlexmdkcs` de 2 para 10 Products, reutilizando oito veículos reais de
  `Legacy/products.csv`; 608/609 e todos os dados existentes foram preservados.

## 2026-07-31 — Sprint 9G: workflow administrativo por veículo

- Consolidado o workspace “Criar políticas” com seletor único de veículo, Policies e combinações.
- Removido o CTA individual “Novo preço”; “Criar preços” passa a ser o fluxo oficial em lote.
- A tabela de preços publica drafts/needs-review pela RPC existente, com confirmação e refresh.
- Adicionada migration com quatro RPCs administrativas auditadas, controle otimista, archive sem
  DELETE e substituição atômica de memberships de Offer draft.
- Policies em uso por Offers ativas são protegidas; registros terminais permanecem imutáveis.
- Headers do Admin e das grades longas permanecem sticky com fundo opaco e z-index explícito.
- Adicionado pgTAP 016 para lifecycle, dependências, atomicidade, concorrência e auditoria.
- A migration foi aplicada exclusivamente ao Staging `shfsjyjxmgwnlexmdkcs` como versão remota
  `20260731172651`; as 16 asserções pgTAP passaram em transação revertida e a conferência posterior
  confirmou zero fixture e zero evento de auditoria residual. Produção e `Legacy` não foram tocados.
- Próxima etapa registrada: importação assistida por IA com staging e aprovação humana.

## 2026-07-30 — Sprint 9E: estabilização da homologação de Pricing

- Corrigida a fronteira Server Action/Client Component do lote de preços, removendo objetos com
  protótipo nulo e adicionando regressão explícita de serialização plain-object.
- Numeric do PostgREST passou a ser canonicalizado imediatamente como decimal string nos adapters
  de Pricing, inclusive referências financeiras e amounts, sem cálculo financeiro em floating point.
- Auth agora distingue sessão ausente de erro técnico, registra timings sanitizados apenas em DEV e
  evita consultas duplicadas na mesma renderização; loaders independentes permanecem paralelos.
- Criado combobox acessível e reutilizável de Product nas telas de preços em lote, policies e offers;
  o display segue `Marca Modelo Versão MY/PY`.
- Batch Policies passou a resolver exatamente um MSRP publicado e uma referência financeira pela
  data de início, sem depender de `endsOn`; prévia e envio agora compartilham a mesma regra temporal.
- A grade de Policies foi condensada em oito colunas, com títulos, taxas fixas e vigências derivados
  no servidor; a busca de Product usa tokens em AND e popup em portal para evitar clipping.
- Preços e valores fixos de policies agora mantêm máscara monetária pt-BR durante a edição, sem
  alterar o decimal canônico persistido; Taxa aceita vírgula decimal e continua usando cálculo exato.
- A máscara monetária normaliza estados transitórios de edição antes de reagrupar milhares, evitando
  corrupções como `1.0000,00`; parsing de persistência permanece estrito e separado do display. O
  payload de policies também canonicaliza `amount` antes da RPC.
- Labels administrativos foram reduzidos a `Taxa` e `Voucher`, preservando identifiers e títulos
  persistidos existentes. A grade de policies foi compactada para caber no desktop sem scroll.
- A migration `20260730223142_fix_manual_policy_batch_open_ended_msrp.sql` substitui somente a RPC
  atômica para aceitar, em policy aberta, MSRP finito válido em `startsOn`; incompatibilidades reais
  continuam rejeitando e revertendo o lote completo.
- A migration foi aplicada somente ao Staging. Testes SQL reversíveis validaram Bônus + IPVA,
  rejeição de MSRP expirado e Taxa 24/0,49/60, todos com zero resíduo após rollback.
- A segunda validação no Staging persistiu atomicamente Trade-in + Taxa + IPVA no batch 16, criando
  três policies `draft`; a Taxa 24/0,49/60 foi confirmada em R$ 6.893,41.
- Falhas da RPC agora são registradas no servidor com correlation ID e erro técnico, mantendo a
  mensagem segura no frontend. Produção e `Legacy` não foram acessados ou alterados.

## 2026-07-29 — Sprint 9D: Offer Builder

- Criada `/admin/prices/offers` com seleção explícita de Product, MSRP, vigência e Policies
  compatíveis, preview monetário exato e listagem de drafts recentes.
- Adicionados validação e caso de uso no core, contratos, adapter server-only e RPC atômica para
  Offer, memberships e auditoria; browser roles não recebem execução.
- A migration `20260729202538` foi aplicada somente em Staging. O teste remoto reversível validou
  duas Policies, reuso entre Offers e rejeição cross-product, preservando os counts após rollback.
- pgTAP 011/012/013 permanece pendente por indisponibilidade da stack local, não por falha da suíte.

## 2026-07-29 — Sprint 9C: Batch Policies

- Criada `/admin/prices/policies/input` para até 100 CommercialPolicies manuais em draft.
- O fluxo preserva as fronteiras UI → Server Action → core → repository → adapter → RPC e resolve
  MSRP e Financial Parameter Set no servidor; cálculos monetários usam `decimal.js`.
- As migrations `20260729190304` e `20260729192018` foram aplicadas somente no Staging. A segunda
  corrige a resolução de variáveis PL/pgSQL identificada pelo primeiro teste transacional.
- Teste remoto fixed/calculated/financing passou com rollback integral. Nenhuma Offer ou membership
  foi criada. pgTAP 011/012 permanece pendente por indisponibilidade da stack local.

## 2026-07-29 — Sprint 9C-0: Financial Reference Foundation

- Preparada migration forward-only para derivar taxas decimais de CDI/spread, impedir vigências
  publicadas sobrepostas e executar rollover transacional com optimistic locking e auditoria.
- Definido spread mensal do MVP em `0,3000%` e aprovado CDI mensal inicial de `1,1458%`, resultando
  em taxa mensal de referência de `1,4458%`; o dado não faz parte da migration.
- Preservadas `manual` e `api_import`, preparando futura ingestão por `source_snapshot` sem crawler,
  API ou fornecedor.
- A migration foi aplicada somente ao Staging `shfsjyjxmgwnlexmdkcs`; V1 foi criada como draft e
  publicada pela função oficial, e o teste de rollover foi revertido sem deixar fixture.
- Adicionado pgTAP para lifecycle, segurança, derivação, imutabilidade, rollover e não regressão.
  A execução local permanece pendente porque `supabase start` não criou a stack neste ambiente.

## 2026-07-28 — Sprint 9B: Batch Prices

- Criada a rota administrativa `/admin/prices/input`, com grade responsiva e pesquisável, linha
  vazia operacional, limite de 100 preços e seleção de todos os Products administrativos, inclusive
  inativos e não públicos.
- Adicionados contratos, validação pt-BR sem floating point, caso de uso, repository e adapter
  dedicado; erros preservam a linha por `clientRowId` e conflitos não sobrescrevem preços existentes.
- A RPC transacional `create_manual_price_batch` persiste batch, rows, outputs, auditoria e preços
  `draft` de forma atômica, com ator/correlation server-side, admin ativo e execução exclusiva por
  `service_role`.
- A proteção de `pricing_import_batches.source_type` permanece no enum físico
  `pricing_source_type`; não foi criada constraint redundante. Batch Policies, Offer Builder,
  publicação e importação por arquivo continuam fora do escopo.
- Adicionados testes de core, adapter, serviço/UI e pgTAP; a suíte SQL local completa passou com 428
  testes após reset integral do Supabase.
- A migration foi aplicada exclusivamente ao Staging `shfsjyjxmgwnlexmdkcs`. O teste funcional
  transacional foi revertido deliberadamente e as contagens antes/depois permaneceram idênticas,
  sem fixture artificial e sem migration pendente.

## 2026-07-28 — Sprint 9A: Pricing Domain V2

- Evoluído o modelo de `CommercialOffer 1:N CommercialPolicy` para Product 1:N Policy e
  Offer↔Policy N:N, com backfill transacional e remoção da FK direta antiga.
- Adicionados lifecycle independente, publicação e auditoria de Policy, composição imutável de Offer
  publicada, validações de Product/vigência e RPCs auditadas de link/unlink com optimistic locking.
- Todas as Policies publicáveis passaram a exigir benefício positivo; manutenção usa valor fixo,
  wallbox/other permanecem monetizados e registro gratuito usa exatamente 1% do MSRP-base.
- Adicionados contratos discriminados, cálculo monetário puro de benefício/preço transacional e
  adaptador Supabase para Policies, Offers e memberships.
- Batch persistente passou a aceitar origem manual e a imutabilidade terminal de
  ProductPublicPrice passou a abranger `ends_on`, `price_type`, `source_reference` e
  `legacy_source_id`.
- Criado ADR-012 e sincronizados domínio, contratos, roadmap e documentação de Pricing. As próximas
  etapas são 9B Batch Prices, 9C Batch Policies e 9D Offer Builder.
- A migration foi aplicada exclusivamente ao Staging `shfsjyjxmgwnlexmdkcs`: 1 Offer e 1 Policy
  legadas foram reconciliadas em 1 membership, sem alteração das contagens de Offers, Policies,
  applications, batches ou preços e sem acesso à Produção.

## 2026-07-27 — Criação e edição administrativa de ProductPublicPrice

- adicionados contratos e casos de uso de criação em `draft` e edição de status não terminais;
- implementada escrita server-side no adapter dedicado, com ator autenticado e concorrência
  otimista por `lock_version`, sem migration ou RPC nova;
- `/admin/prices` recebeu formulário acessível, feedback, refresh da lista e BRL sem centavos;
- publicação, revisão, rejeição, arquivamento, Offers, Policies e filtros permanecem pendentes.

## 2026-07-27 — ProductPublicPrice administrativo em leitura

- criada a rota `/admin/prices` dentro do Admin existente, com loading, sucesso, vazio, erro e
  paginação server-side;
- adicionados entidade, tipos monetários/status, DTOs, repository e caso de uso mínimos de leitura;
- adicionado `ProductPublicPriceSupabaseAdapter`, dedicado a Pricing e sem alteração do adapter
  legado;
- adicionados mapeamento defensivo, formatação pt-BR e testes de core, adapter, service e UI;
- documentada a divergência de `ends_on` resolvida pela migration versionada mais recente;
- mantidos fora do escopo escrita, publicação, CommercialOffer, CommercialPolicy e
  `commercial_policy_applications`.

## 2026-07-27 — Auditoria do Admin para evolução de Pricing

- documentado o inventário completo das rotas, camadas, componentes, autenticação, autorização,
  contratos, acessos a dados e testes da área administrativa Next.js existente;
- registrado o mapa de dependências por tela e a aderência ao domínio vigente em que
  `CommercialPolicy` pertence diretamente a `CommercialOffer`;
- classificados gaps, dependências legadas, riscos e componentes reutilizáveis, sem alteração de
  código funcional ou banco;
- definido roadmap incremental do MVP-A preservando o Admin atual e tratando
  `commercial_policy_applications` somente como compatibilidade histórica.

## 2026-07-26 — Fechamento da revisão técnica de pricing

- Adicionado o fluxo transacional `publish_commercial_offer`, independente do modelo legado de
  applications, com MSRP publicado obrigatório, validação completa das policies, auditoria,
  bloqueio de UPDATE direto e proteção de DELETE para offers terminais.
- Ausência de rebate passou a ser `NULL/NULL`; o rateio agregado usa maiores restos em centavos sem
  valores negativos. Voucher, maintenance e `other` legado receberam validações consistentes entre
  SQL e TypeScript.
- Tipos de pricing foram centralizados em contracts, valores deprecated documentados e relatórios
  passaram a separar ocorrências, offers, policies, prices, sources e entidades bloqueadas.
- Migration e pgTAP foram preparados, sem aplicação, backfill, escrita ou publicação.

## 2026-07-26 — Finalização da migration de pricing legado

- Oficializada a alocação auditável de `total_dealer_rebate`: componentes explícitos prevalecem e o
  total sem detalhamento é rateado por benefício positivo entre retail, trade-in e financiamento,
  com ordem determinística, resíduo controlado e bloqueio quando não alocável.
- Adicionados `free_registration`, `free_maintenance`, `fuel_or_recharge_voucher` e suporte final a
  `free_wallbox`, além de `non_monetized`, parâmetros específicos e validação de publicação por tipo.
- O dry-run passou a gerar `dealer-rebate-allocation-analysis.csv`; os falsos mismatches agregados
  foram removidos sem reclassificar `others_bonus` ou criar policy genérica.
- Migration e testes SQL foram ampliados sem aplicação, escrita, backfill ou publicação.

## 2026-07-26 — Pricing legacy dry-run 3.0.0

- Introduzidos candidatos de `commercial_offers` como agregado pai por linha legacy, com vínculo ao
  MSRP versionado, policies da mesma offer, accumulators OR somente para duas ou mais policies e
  relatórios específicos de offers, prices, policies e issues informativos.
- Corrigidos os 254 falsos financiamentos incompletos: `0/0/0` e `NULL/NULL/NULL` agora significam
  ausência de financiamento; os 459 casos reais usam CDI mensal composto + spread de 0,30 p.p. e
  diferença de valores presentes.
- Confirmados seguro em 3% do MSRP por ano e IPVA proporcional, com base de cálculo versionada;
  divergência do total histórico passou a `LEGACY_CALCULATION_METHOD_DIFFERENCE` informativa.
- Ampliada a migration futura, não aplicada, com `commercial_offers`, FKs, índices, constraints,
  imutabilidade terminal e validação de publicação independente por tipo de policy.

## 2026-07-26 — Pricing legacy dry-run 2.0.0

- Mapeados rebates de varejo, trade-in e taxa para `dealer_rebate_amount`, com reconciliação separada
  de `total_dealer_rebate`, preservando zero e excluindo rebate do benefício do cliente.
- Implementados IPVA proporcional pelo mês da oferta, grupos OR provisórios, CDI efetivo anual de
  14,78% convertido por capitalização composta e financiamento pelo método oficial de valor presente,
  com comparativo de total pago e rastreabilidade do parameter set.
- Ampliados reconciliação, análise de termos financeiros e samples determinísticos; criada migration
  estrutural idempotente, sem execução, backfill ou publicação.

## 2026-07-26 — Pós-validação do restore local de pricing

- Corrigido o falso sucesso do restore: o fallback agora executa `pg_restore` em `postgres:17` com o
  snapshot montado como somente leitura, `--dbname` obrigatório e sem `--file`; `RESTORED_LOCALLY`
  só é emitido após validar as sete contagens explícitas esperadas no banco local.

## 2026-07-26 — Correção de bindings Docker do restore de pricing

- A detecção da porta PostgreSQL agora normaliza publicações IPv4 e IPv6 equivalentes para o mesmo
  mapeamento lógico `54322 -> 5432/tcp`, preservando a rejeição de portas, protocolos, endereços e
  mapeamentos conflitantes.
- O preflight local também aceita o IP privado interno exato do container PostgreSQL inspecionado,
  com normalização IPv4/IPv6 e CIDR, sem aceitar correspondência apenas por sub-rede ou endereço
  remoto.

## 2026-07-26 — Exportação oficial do snapshot legado de pricing

- Criado `export-pricing-legacy-snapshot.ps1` para validar origem remota autorizada e somente leitura,
  gerar dump custom data-only das sete tabelas permitidas e publicar somente após TOC, SHA-256 e
  validação pelo script existente.
- Adicionados `psql`/`pg_dump` locais com fallback `docker run postgres:17`, credenciais via ambiente
  temporário, exclusão e rejeição de `SEQUENCE SET`, arquivos temporários e manifesto sanitizado.
- Registrado o snapshot manual validado em 2026-07-26 (262858 bytes, SHA-256
  `ad982044e1c93dc98e47f180a128d6d7d088fa4ecb0a8c05d88ddd6c6cc0648c`), sem afirmar restore ou
  dry-run real.
- Ampliada a suíte PowerShell com exportação integral simulada, allowlist remota, confirmação,
  prioridade local/Docker, segurança de argumentos, hash/manifesto e preservação em falha, sem rede.

## 2026-07-26 — Fallback Docker para snapshots de pricing

- Centralizada em `PricingSnapshot.Common.psm1` a resolução e execução de `psql` e `pg_restore`,
  preservando prioridade para executáveis locais e adicionando fallback automático via `docker exec`.
- O container PostgreSQL possui default configurável, é inspecionado quanto a existência, estado
  `running`, health `healthy` e mapeamento da porta local para a porta interna; dumps seguem por
  `stdin`, sem cópia, instalação ou mudança de imagem.
- Mantidos argumentos seguros, validações, allowlist, fluxo, relatórios e contrato do manifesto; a
  senha continua somente em `PGPASSWORD` temporário e não aparece em argumentos ou mensagens.
- Ampliada a suíte PowerShell com cenários de prioridade local, fallback, Docker ausente, container
  inexistente/unhealthy e estabilidade do manifesto, sem conexão ou alteração de banco.

## 2026-07-25 — Preparação de fotografia local do legado de pricing

- Criados três scripts PowerShell e um módulo comum para validar dump autorizado, restringir o alvo
  à stack local, restaurar somente as sete tabelas legadas necessárias e encadear automaticamente o
  pricing dry-run.
- Implementadas validações fail-closed de caminho, tamanho, extensão, SHA-256, formato/TOC,
  allowlist, owner, comandos destrutivos e argumentos perigosos, sem flag de bypass remoto.
- A restauração exige confirmação explícita, destino local vazio, transação única e opções data-only;
  credenciais ficam fora de argumentos, saídas e manifesto.
- Adicionado manifesto sanitizado com identidade local, contagens, resultado, hash comparável e
  status, além de regras de `.gitignore` para dumps, snapshots, SQL restaurado e relatórios locais.
- Criada suíte PowerShell com 11 cenários, incluindo execução do dry-run sobre fixture e validação do
  manifesto, sem conexão de banco. Nenhuma migration, acesso remoto, backfill ou gravação no domínio
  de pricing foi realizada nesta etapa.

## 2026-07-25 — Dry-run local do legado de pricing

- Criado `@compra-car/pricing-dry-run`, com leitura PostgreSQL em transação `REPEATABLE READ READ
ONLY`, bloqueio de host remoto e identidade sanitizada, sem DML, DDL, RPC ou migration.
- Separados módulos de leitura, decimal exato, canonicalização, classificação, fingerprints,
  reconciliação, cobertura de views e geração de relatórios determinísticos.
- Implementadas as classificações de preço, oito componentes/evidências comerciais, conflitos,
  rebates não convertidos, totais somente conciliados e sugestões de combinação nunca publicáveis,
  com os 16 issue codes mínimos.
- Adicionados dez relatórios JSON/CSV/README, baseline comparativa, cutoff, versão do algoritmo,
  hash sem `executedAt` e opção de falha quando a fotografia muda.
- A fixture gerou 5 candidatos de preço, 1 conflito, 9 candidatos de política, 1 sugestão de
  acumulador e 11 itens de revisão. A stack local sem seed gerou relatórios vazios e divergência
  integral da baseline, sem qualquer gravação de banco ou acesso remoto.
- Adicionados 9 testes unitários cobrindo dinheiro decimal, preços, componentes, AND/OR,
  fingerprints, CSV, hash, reconciliação e bloqueio de banco remoto.

## 2026-07-25 — Views de leitura da Sprint 9

- Criada `20260725191747_create_pricing_read_views.sql` com cinco views `security_invoker` para
  períodos de preço publicados, preço vigente, aplicações de políticas, acumuladores materializados
  e compatibilidade paralela v2.
- A leitura corrente exclui preços futuros e estados não publicados, deriva o fim pelo próximo
  `starts_on` e representa ausência sem fallback zero.
- As views comerciais expõem somente contratos sanitizados; acumuladores retornam valores já
  materializados e IDs de membros em ordem determinística, sem somar políticas isoladas.
- `vw_product_value_current_v2` preserva as oito colunas, ordem e tipos da view legada, troca apenas
  a origem do preço e mantém explicitamente o cálculo legado de valor percebido, que não possui
  equivalente seguro no novo modelo. `vw_product_value_current` não foi alterada.
- Default ACLs foram neutralizadas; `public`, `anon` e `authenticated` não têm acesso e
  `service_role` possui somente SELECT. Foram adicionados 33 testes pgTAP; reset limpo e os 326
  testes SQL passaram exclusivamente na stack local, sem backfill ou acesso remoto.

## 2026-07-25 — Validação e publicação transacional da Sprint 9

- Criada `20260725184656_create_pricing_validation_and_publication_functions.sql` com quatro funções
  públicas para publicar preço, parâmetros financeiros, política e acumulador, seis helpers internos
  e sete triggers de proteção.
- As RPCs validam admin ativo pelo `profiles`, estado, lock otimista, correlation ID, domínio e
  auditoria atômica; somente `service_role` possui `EXECUTE`, sem acesso de browser ou helper público.
- Implementadas validações dos oito tipos, `scope_snapshot.productIds` exato, MSRP/parameter set
  publicados, snapshots v1, fórmulas `numeric`, HALF_UP e intermediários do financiamento com
  tolerância decimal máxima de `1e-10`.
- Acumuladores calculam fingerprint canônico por IDs ordenados, materializam somente produtos na
  interseção dos membros e somam `monetary_value` já congelado antes da publicação.
- Publicação direta pelo `service_role` foi bloqueada sem variável de sessão; rows de batches
  promovidos/arquivados, outputs promovidos e reviews históricas ficaram imutáveis, inclusive contra
  nova review depois da promoção.
- Adicionadas 74 asserções pgTAP e ajustadas fixtures/contagem estrutural afetadas; reset limpo e os
  293 testes SQL passaram exclusivamente na stack local. Nenhum banco remoto foi acessado ou
  alterado.

## 2026-07-25 — Lifecycle e proteção de auditoria da Sprint 9

- Criada `20260725182545_create_pricing_lifecycle_and_audit_triggers.sql` com quatro funções
  `SECURITY INVOKER` e 23 triggers, sem funções completas de publicação ou writer genérico de
  auditoria.
- Automatizados `updated_at` e `lock_version` nas sete tabelas aplicáveis; o incremento ignora valor
  informado pelo caller e é sempre exatamente `OLD.lock_version + 1`.
- Tornada `pricing_audit_events` append-only também contra UPDATE/DELETE do owner e bloqueados
  regressão de estado terminal, delete e alterações materiais em preços, parâmetros, políticas,
  aplicações, acumuladores e imports em estado terminal.
- Funções com `search_path = ''` e `EXECUTE` revogado de `public`, `anon`, `authenticated` e
  `service_role`; RLS, grants mínimos e default privileges globais permaneceram inalterados.
- Adicionadas 43 asserções pgTAP e ajustado o teste estrutural para o estado pós-lifecycle; reset
  limpo e os 219 testes SQL passaram exclusivamente na stack local. Nenhum banco remoto foi
  acessado ou alterado.

## 2026-07-25 — Importação, revisão e auditoria da Sprint 9

- Criada `20260725180750_create_pricing_import_and_audit_tables.sql` com quatro enums e cinco
  tabelas para batches, linhas, outputs, revisões humanas e eventos de auditoria.
- Adicionadas as três FKs RESTRICT de `source_import_row_id` das tabelas core para
  `pricing_import_rows`, após confirmar localmente que não havia referências preenchidas.
- Implementados 16 checks, 16 FKs nas tabelas novas, sete mecanismos de unicidade e 19 índices
  explícitos, incluindo exactly-one-output, allowlists, SHA-256, datas, notas e snapshots.
- RLS e ACLs mínimas foram aplicados no mesmo arquivo: sem acesso de browser; quatro tabelas
  operacionais com SELECT/INSERT/UPDATE para `service_role`; auditoria com somente SELECT/INSERT;
  sequences com USAGE/SELECT.
- Adicionadas 47 asserções pgTAP; os 176 testes SQL passaram exclusivamente na stack local. Nenhum
  banco remoto, objeto legado, default privilege global ou consumer foi alterado.

## 2026-07-25 — Segurança do schema core de preços da Sprint 9

- Criada `20260725175159_secure_pricing_core_schema.sql` para habilitar RLS nas sete tabelas core e
  neutralizar, somente nesses objetos, as ACLs amplas herdadas dos default privileges da baseline.
- `public`, `anon` e `authenticated` ficaram sem privilégios nas tabelas e nas seis sequences
  identity; nenhuma policy ou acesso direto de browser foi criado.
- `service_role` recebeu explicitamente SELECT/INSERT/UPDATE nas tabelas e USAGE/SELECT nas
  sequences, sem DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN ou UPDATE de sequence.
- Adicionadas 17 asserções pgTAP de segurança e atualizado o teste estrutural para exigir RLS; os
  129 testes SQL passaram exclusivamente na stack local descartável.
- Default privileges globais, owners, objetos legados, migrations anteriores e `Legacy`
  permaneceram inalterados; nenhum banco remoto foi acessado ou alterado.

## 2026-07-25 — Primeira migration estrutural da Sprint 9

- Criada a migration forward-only `20260725172755_create_pricing_types_and_core_tables.sql` com os
  cinco enums e as sete tabelas centrais de preços públicos, parâmetros financeiros, políticas,
  aplicações e acumuladores, sem dados, backfill, views, RLS, comandos de grant/revoke ou funções.
- Implementadas apenas constraints locais e índices documentados; regras transacionais de
  publicação, cálculo, auditoria, segurança e importação permanecem nas migrations seguintes.
- Adicionada suíte pgTAP estrutural com 39 asserções; o reset e os 112 testes SQL do repositório
  passaram exclusivamente na stack Supabase local descartável.
- Nenhum banco remoto foi acessado ou alterado, e nenhuma migration anterior ou conteúdo de
  `Legacy` foi modificado.
- Confirmado localmente que default privileges da baseline concedem ACLs amplas aos novos objetos;
  por isso, a migration estrutural não deve ser aplicada isoladamente em ambiente compartilhado
  antes da migration de segurança com RLS e revokes explícitos.

## 2026-07-25 — Revisão final da arquitetura da Sprint 9 antes das migrations

- Separados `input_monetary_value`, input opcional por aplicação/produto, e `monetary_value`, valor
  econômico final obrigatório e congelado.
- Formalizadas as semânticas de fixed amount, percentual de MSRP, valor presente e estimativa
  manual, com campos/constraints de publicação específicos para os oito tipos enum do MVP.
- Consolidado que zero só existe em draft/needs_review, tipos dinâmicos ficam fora do MVP e
  benefícios novos usam `other + manual_amount`.
- CDI/spread continuam sem valor real definido: não bloqueiam tabelas ou drafts, mas bloqueiam
  publicação de financiamento sem parameter set manual versionado e publicado.
- Nenhuma migration, implementação funcional ou alteração de banco foi executada nesta revisão.

## 2026-07-25 — Arquitetura da Sprint 9: preços e políticas comerciais

- Aceito o ADR-011 como detalhamento definitivo do modelo alvo iniciado no ADR-009, separando preço
  público, política, aplicação monetária por produto, acumuladores e importações revisáveis.
- Documentados o schema alvo completo, o plano forward-only de migração/backfill e as regras
  versionadas de cálculo, incluindo valor presente do financiamento subsidiado e snapshots.
- A arquitetura preserva o legado, mantém `vw_product_value_current` temporariamente e envia zero,
  duplicidades e relações E/OU ambíguas para `needs_review`.
- Esta etapa não criou código funcional, migration ou objeto de banco e não alterou Appsmith,
  Next.js, schema ou dados.

## 2026-07-25 — Início da Sprint 9: investigação de preços e políticas comerciais

- Iniciada a inspeção somente leitura do modelo legado, dos dados remotos e dos consumidores de
  preço/política no MVP-a, MVP-u e Appsmith histórico.
- Criado `docs/data/PRICE_AND_COMMERCIAL_POLICY_INVENTORY.md` com inventário estrutural e de código,
  perfil atualizado, fluxo atual, lacunas de CRUD, opções de modelagem, riscos, perguntas de negócio
  e proposta de subtarefas.
- A investigação recomenda avaliar uma migration incremental alinhada ao ADR-009, mas nenhuma
  implementação, migration ou alteração de banco foi executada ou declarada concluída.

## 2026-07-24 — Restauração de Auth Profiles após a baseline

- Identificada a ausência, na baseline legada, do trigger de `auth.users` que cria exatamente um
  `public.profiles`; a omissão fazia os 18 testes seguintes falharem em cascata sobre perfis
  inexistentes.
- Adicionada migration incremental e idempotente para reconciliar funções, triggers, constraints,
  foreign keys, RLS, policies e privilégios da fundação Auth sem modificar a baseline ou dados
  válidos.
- A migration usa `CREATE OR REPLACE FUNCTION`, recria triggers e policies nominalmente e só
  adiciona ou substitui constraints e foreign keys quando ausentes ou divergentes.

## 2026-07-24 — Integridade do domínio de Specs

- Adicionada suíte pgTAP read-only em `supabase/tests/spec_integrity.sql` para validar seleção única
  de scale, modelagem binary, codes, referências, duplicidades, tipos, numeric, catálogo e coerência
  de `spec_set`.
- Cada violação inclui diagnóstico contextual e o relatório final agrega o total de inconsistências.
- Removido `SET TRANSACTION READ ONLY` porque `plan()` pode depender de objetos temporários internos
  do pgTAP. O arquivo permanece sem DML/DDL explícito sobre tabelas permanentes e depende da
  transação revertida por `supabase test db`, além do `ROLLBACK` final.

## 2026-07-24 — Sprint 8: administração de equipamentos e especificações

- Criada `/admin/products/[id]/specs` com ficha contínua, hierarquia real, busca client-side,
  grupos recolhíveis, contadores e edição inline de numeric, binary e scale.
- Adicionados modelo, porta e casos de uso no core para merge do catálogo, validação numeric,
  exclusividade scale, conversões e lote de persistência.
- Numeric aceita vírgula/ponto e duas casas; vazio remove a associação. Binary marcado/desmarcado é
  válido e scale usa dropdown único com `-`.
- Corrigido o merge de binary para preservar ausência de associação como `null`, sem confundi-la
  com `is_present = false`; contadores agora ignoram somente o estado não informado, e a UI usa um
  controle compacto de três estados que mantém `false` explícito no salvamento e no reload.
- Torque aceita entrada Nm/kgfm e persiste apenas Nm usando os fatores lidos de
  `unit_conversions`; `PW_0036` permanece `kg/Nm`.
- O adapter passou a ler specs/valores/conversões e executar upsert/delete coletivos sem acesso
  Supabase na UI, migration ou alteração remota.
- Adicionados acessos pela lista, edição e modal pós-criação, testes de domínio/adapter/UI e
  documentação da limitação transacional e do MVP-u.

## 2026-07-24 — Sprint 7: duplicação administrativa de veículos

- Corrigida a duplicação para copiar `product_specs` de forma independente, preservando
  `equipment_id`, numeric, binary `true`/`false`, scale e `input_unit`, sem copiar IDs ou timestamps.
- Adicionado `DuplicateAdministrativeVehicle`, Server Action específica e compensação segura do
  novo produto quando a cópia da ficha falha; falha de compensação sinaliza o ID incompleto.
- O diálogo pós-sucesso agora oferece revisão direta da ficha copiada no novo ID.
- Implementada `/admin/products/[id]/duplicate` como um novo Create preenchido, com leitura
  server-side da origem, `notFound()` e sem transportar o ID original.
- Reutilizados formulário, normalização, validação e criação; persistência de specs permanece
  isolada no adapter.
- Adicionada ação Duplicar na listagem e modo visual com título e botão “Criar veículo”.
- Mantidos o conflito normal de duplicidade, as regras Public/Active e o modal de criação apontando
  para o novo veículo.
- Confirmado por desenho e testes que preços, imagens, documentos e histórico não são copiados.
- Adicionada cobertura da rota, origem, valores iniciais, ausência do ID, conflito, criação,
  normalização, status, navegação e limites de dados relacionados.
- Nenhuma migration, alteração de schema, escrita remota, commit, push ou deploy foi realizada.

## 2026-07-23 — Sprint 6: edição administrativa de veículos

- Implementada `/admin/products/[id]/edit` com carregamento server-side, `notFound()` para produto
  inexistente, valores iniciais e permanência na página após salvar.
- Generalizado `admin-product-form.tsx` para Create/Edit sem duplicar campos ou regras; a edição
  exibe confirmação inline, valores normalizados e bloqueio durante submissão.
- Adicionados caso de uso de atualização no core, Server Action exclusiva e métodos mínimos de
  leitura/atualização na porta administrativa e no adapter Supabase.
- A duplicidade normalizada exclui o próprio ID e continua protegida pelo tratamento de conflito
  exato do índice único.
- Confirmada em inspeções versionadas a ausência de trigger de aplicação; `updated_at` passou a ser
  definido explicitamente pelo adapter, sem migration.
- Adicionados links Editar na listagem e no modal pós-criação.
- Ampliados testes de carregamento, inexistência, preenchimento, normalização, validação,
  duplicidade, atualização, `updated_at` e navegação.
- Duplicação, specs, preços, imagens, exclusão, auditoria histórica e mudanças de schema permanecem
  fora do escopo.

## 2026-07-23 — Sprint 5: criação administrativa de veículos

- Implementada `/admin/products/new` com os sete campos aprovados, layout responsivo e defaults
  privados/inativos.
- Adicionados normalização, validação, porta e caso de uso reutilizáveis para criação, edição e
  duplicação futuras.
- Ampliado o adapter server-only com busca normalizada de duplicidade e insert explícito somente em
  `products`, retornando o ID gerado e traduzindo conflito único sem expor erro bruto.
- Preservada autorização `admin` antes da construção do adapter privilegiado; a listagem é
  revalidada após sucesso.
- Adicionado diálogo acessível de sucesso; edição e equipamentos permanecem visíveis, desabilitados
  e sem links para rotas futuras.
- Adicionados testes de regras, segurança, persistência e estrutura da interface.
- Adicionados consulta SQL e script versionável para auditoria somente leitura de specs. A execução
  remota inspecionou 59 `numeric`, 171 `binary` e 26 grupos `scale`; encontrou três divergências de
  `detail = spec_set`, sem duplicidade de opção `scale` ou identidade ausente.
- Nenhuma migration, escrita remota de teste, edição/duplicação/exclusão, spec, preço ou imagem foi
  incluída.
- Refinamento final: anos convertidos em selects dependentes e dinâmicos, controles Ativo/Público
  simplificados, filtros administrativos por search params e consulta server-side com AND.
- Cabeçalhos administrativo, da página/filtros e da tabela mantidos visíveis no desktop por offsets
  sticky acumulados; no mobile, o conteúdo adicional permanece no fluxo normal.

## 2026-07-23 — Auth, áreas autenticadas e listagem administrativa

- Consolidada a autenticação SSR com Supabase Auth, cookies, Middleware, login e logout server-side.
- Protegidas as áreas `seller` e `admin` por profile, status e role, com `admin` herdando acesso seller.
- Adicionada navegação autenticada reutilizável para seller e shell administrativo persistente e responsivo.
- Implementadas a visão geral `/admin` e a listagem somente leitura `/admin/products`, sem Create, edição, duplicação ou exclusão.
- Adicionados DTO, serviço server-side, estados de dados/vazio/erro e consulta administrativa estreita pelo adapter legado.
- Aplicada e validada a migration `20260721222256_create_auth_profiles.sql`; o teste pgTAP passou sem persistir fixtures.
- Validações do marco: lint, typecheck, 135 testes e build de produção aprovados antes do commit `75edb4b`.

## 2026-07-23 — Correções bloqueantes de Auth

- Corrigida a preservação dos cookies emitidos pelo Supabase SSR em respostas normais e redirects do Middleware.
- Separados explicitamente os clients Auth server-side read-only e mutável; falhas de escrita deixam de ser ignoradas em Server Actions.
- Corrigido o logout para validar `signOut`, falhar sem falso redirect de sucesso e registrar apenas mensagem segura.
- Fortalecidos testes de cookies, Middleware, logout, redirects internos e filtros comportamentais de `getVehiclesByIds`.
- Registrado o congelamento operacional da migration de profiles, a necessidade de migration forward-only se `vendedor` já existir e a pendência de usuários Auth preexistentes; nenhum SQL foi alterado ou executado nesta rodada.
- Mantida como pendência funcional a decisão futura de exigir specs ativas em `getVehiclesByIds`.

## 2026-07-23 — Fundação mínima de Auth

- Adicionado `@supabase/ssr` com clients Auth browser e server separados do client legado.
- Implementados sessão SSR em cookies, renovação por `middleware.ts`, `/login`, logout server-side e redirect interno seguro por role.
- Implementada autorização server-only por `public.profiles`, com falha fechada para profile ausente, `pending`, `disabled` ou role inválida.
- Protegidos `/`, `/comparar`, `/admin` e as Server Actions do catálogo; `admin` também acessa a área `seller`.
- Criado somente o esqueleto de `/admin`, sem CRUD administrativo.
- Corrigida a consulta direta de veículos por IDs para exigir `is_active = true` e `is_public = true`.
- Corrigidos migration, trigger e testes SQL não aplicados de `vendedor` para `seller`.
- Adicionados contratos Auth mínimos e testes de capabilities, route policy, redirects, validação de usuário/profile e elegibilidade do catálogo.
- Nenhuma migration foi executada, nenhum banco remoto foi alterado e nenhum usuário real foi criado.

## 2026-07-23 — Aplicação Next.js única

- Registrado no ADR-010 que o Compra Car terá uma única aplicação Next.js, com áreas `seller` e `admin` sobre o mesmo Supabase.
- Definido que `admin` também acessa a área `seller` e que a interface pode apresentar as roles como “Administrador” e “Vendedor”.
- Appsmith descontinuado como arquitetura-alvo; exports, inventários, roteiros e integrações existentes permanecem preservados somente como referência histórica, sem novas implementações.
- ADR-007 mantido como registro da decisão anterior e marcado como parcialmente substituído.
- Corrigido o título interno do ADR de separação entre MSRP e políticas comerciais de ADR-008 para ADR-009, alinhando-o ao nome do arquivo e eliminando a colisão com o ADR de autenticação.
- Registrada a inconsistência entre a role `seller` agora aprovada e o valor `vendedor` ainda presente na migration e nos testes SQL não aplicados; a reconciliação é obrigatória antes de qualquer aplicação.
- Autenticação, `/admin`, clients SSR e autorização permanecem planejados e não foram declarados como implementados.
- Nenhum código funcional, banco, migration ou export histórico foi alterado.

## 2026-07-22 — Planejamento da Sprint 1 do MVP-a

- Inventariado o repositório em busca do export atual do Appsmith; confirmada apenas infraestrutura histórica, sem páginas, queries, widgets ou JS Objects exportados.
- Documentados escopo, contrato de dados, mapeamento físico, análise das funções de duplicação, SQL proposto, plano de testes e configuração dos widgets para Gestão de Produtos.
- Recomendada, de forma condicionada à confirmação do export, a sobrecarga explícita `duplicate_product_simple(integer, smallint, smallint, boolean)`, sem cópia de preços ou políticas.
- Nenhuma tela, migration, query remota ou alteração no Supabase foi executada.
- Auditado o export nativo `appsmith/exports/Compra Car App MVP.json` sem alterar o original: três páginas, 27 widgets, 11 actions PostgreSQL, um datasource e nenhum JS Object.
- Confirmado que `Admin Modelos` lista produtos, altera apenas `is_active` e chama `duplicate_product_simple` sem casts; criação, edição geral e gestão de `product_specs` ainda não existem.
- A varredura não encontrou credenciais preenchidas; foi registrada apenas uma referência de hostname Supabase, sem segredo de autenticação.
- Corrigidas referências documentais obsoletas sobre a ausência do export e separadas as confirmações de export/estrutura das pendências de permissão, role e transações.
- Preparado o roteiro do primeiro lote de `Admin Modelos`: listagem com `is_public`/`spec_count`, pesquisa, filtros e duplicação tipada com validação e tratamento de erro, sem alterar o export ou o Supabase.

- 2026-07-21: Sprint 2.1 versiona a fundação de autenticação no Supabase com enums de role/status, `public.profiles`, criação transacional de profiles, manutenção de ciclo de vida, grants mínimos, RLS, policies de autosserviço e testes SQL; nenhum banco local ou remoto recebeu a migration nesta entrega. A numeração documental da decisão de autenticação foi corrigida para ADR-008.

Todas as mudanças relevantes deste projeto serão documentadas neste arquivo.

O formato segue [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).

## [Unreleased]

### Added

- 2026-07-19: definição documental histórica da arquitetura de autenticação e autorização com Supabase Auth, cookies SSR, convite fechado, roles então nomeadas `admin`/`vendedor`, profiles autorizáveis, RLS e plano das Sprints 2 a 4; o ciclo explícito de status e o nome `seller` foram refinados posteriormente.
- 2026-07-19: implementação do MVP do motor de comparação com o primeiro veículo como referência, resultados completos para `binary` e `numeric`, estados de empate/desconhecido e exclusão explícita de ranking `scale`.
- Adição do filtro “Ver destaques”, destaque exclusivo das vantagens da referência e suporte à seleção de dois ou mais veículos.
- Adição da migration de dados que define `specs.value_direction = 'Positive'` para o item numeric `Power windows`.
- Redesign da tabela de comparação com cabeçalho e primeira coluna fixos, superfície única de rolagem, cabeçalhos compactos de veículos, estados visuais e tratamento responsivo para grandes matrizes.
- Refinamento da tabela com duas colunas de veículos visíveis em 390 px, presença binary por indicador circular, checks alinhados em slot fixo e formatter brasileiro para torque, relações peso/potência, telas e cilindrada.
- Correção final da apresentação de presença, remoção do placeholder legado `unit` e regra temporária que equipara ausência a `false` somente na comparação `binary`.
- 2026-07-18: implementação do domínio puro em `packages/core`, com `Vehicle`, `ComparisonItem`, valores discriminados, resultado agrupado e erros tipados.
- Implementação dos casos de uso `ListAvailableBrands`, `ListAvailableModels`, `ListAvailableVehicles`, `GetVehiclesByIds` e `CompareVehicles`.
- Definição de `VehicleRepository` e `ComparisonRepository` como portas normalizadas, sem dependência do Supabase.
- Criação de DTOs e reexportações públicas em `packages/contracts`, sem duplicar os tipos do core.
- Adição de 14 testes unitários com Vitest e repositórios in-memory.
- Criação dos ADRs 001 a 005 para identidade por `code`, itens `scale`, isolamento do legado, distinção entre atividade e publicação e autenticação posterior.
- Transformação do repositório em monorepo pnpm 10 + Turborepo 2.
- Criação da infraestrutura de `apps/web` com Next.js 15, App Router, React 19, TypeScript, Tailwind CSS, ESLint e Prettier.
- Preparação de deploy no Railway por meio de `railway.json`.
- Configuração de PWA instalável com manifesto, ícones e modo `standalone`, sem service worker ou funcionalidades offline.
- Criação inicial do Engineering Hub e dos documentos de fundação.
- Preparação da inspeção mínima e somente leitura do Supabase atual e de seus scripts SQL.
- Implementação do `LegacySupabaseAdapter` somente leitura sobre `products`, `specs` e `product_specs`.
- Adição do cliente Supabase server-only, DTOs legados, mappers explícitos, erros seguros e consultas em lote sem N+1.
- Adição de 17 testes do adaptador e 3 testes de integração opt-in, sem credenciais obrigatórias em CI.
- Registro da ausência de FK física em `product_specs.product_id`, da preservação de encoding legado e do ADR-006.
- Conclusão da Fase 3 com o primeiro vertical slice funcional de seleção de veículos, conectando UI, Server Actions, cache do Next.js, casos de uso e `LegacySupabaseAdapter`.
- Adição do composition root de catálogo, DTOs públicos de apresentação e tratamento seguro de erros.
- Adição dos seletores progressivos `Marca → Modelo → Veículo`, seleção de até três veículos e navegação para a futura comparação.
- Conclusão da Fase 4 com comparação server-rendered de dois ou três veículos, agrupada por categoria e preservando a ordem da seleção.
- Adição de parsing seguro da URL `vehicles`, cache ordenado com tags, DTOs públicos de comparação e estados públicos de erro.
- Adição do filtro “Mostrar apenas diferenças”, tabela responsiva e 12 testes unitários da camada web.

### Changed

- 2026-07-20: registro histórico do refinamento documental da autenticação antes da Sprint 2: profiles usariam status `pending`/`active`/`disabled`; novos usuários eram então nomeados `vendedor`/`pending`; promoção a `admin` era explícita; fluxos de convite, aceite, desativação e reativação registrariam seus atores e timestamps; MFA de `admin` e `audit_log` permaneciam evoluções futuras, sem implementação.
- Consolidação do estado real do repositório, separando o comparador público implementado do comparador administrativo planejado.
- Atualização das pendências de dados para distinguir o mapeamento confirmado no repositório da validação ainda necessária no Supabase e no Appsmith atuais.
- Atualização do roadmap e do checklist para incorporar as Fases 1 e 2 do backoffice administrativo.
- Consolidação de `Vehicle` como combinação comercial de marca, modelo, versão, ano-modelo e ano de produção.
- Catálogo público condicionado a `isActive`, `isPublic` e existência de ao menos um item comparável com valor válido conforme a semântica confirmada de `product_specs`.
- Cada `ComparisonItem.code` passa a identificar uma linha independente; itens `scale` não possuem cardinalidade no MVP.
- Registro do backlog pós-MVP para cardinalidade, agrupamento visual, combinações, taxonomia, importador e prefixes legados.
- Atualização da documentação para refletir o monorepo, o domínio implementado e a separação entre core e infraestrutura.
- Refinamento da identidade comparável e separação entre diferença e vantagem.
- Correção da ordem de execução: Supabase atual, inspeção mínima, adaptador legado, validação dos contratos, UI, MVP e piloto.
- Remoção da nova carga do Excel e de alterações estruturais amplas do banco como pré-requisitos do MVP.

# 2026-07-31 — Sprint 9F: combinação de políticas

- Refatorado o Offer Builder para lote de até 100 combinações e 11 categorias determinísticas.
- Adicionados `loyalty_bonus` e a RPC atômica `create_commercial_offer_batch`.
- MSRP e vigência são derivados no servidor; tudo aberto é rejeitado antes da persistência.
- Adicionados logging com correlation ID, testes e documentação.

# 2026-07-31 — Sprint 9F.1: refinamento e proteção de status

- Compactados os labels `Emplac.` e `Manut.` e centralizado verticalmente o conteúdo da matriz.
- Corrigido o guard específico de rollover no trigger terminal compartilhado sem alterar suas regras.
- Arquivados de forma controlada no staging os drafts de teste 17/18/19 do Dolphin; 20/21/22
  permaneceram drafts e únicos nos respectivos tipos elegíveis.
- Registrada a Sprint 9G de gestão de Policies e combinações como próxima etapa.

## Sprint 9G.2 — rollover temporal de preços públicos

- A publicação de um novo MSRP passa a encerrar, de forma atômica e auditada, o preço publicado
  sobreposto em `starts_on - 1`, com lock otimista e serialização por produto.
- Adicionada a RPC administrativa `rollover_product_public_price` para reparar timelines já
  publicadas sem desabilitar a imutabilidade; publicações retroativas diante de preço posterior são
  rejeitadas e timelines com múltiplos predecessores exigem saneamento explícito.
- Corrigido o fixture Haval da Sprint 9G.1 para terminar em 2026-07-31.

## Sprint 9G.3 — estabilização final de UX e workflow

- A listagem de preços públicos ganhou ordenação server-side determinística, inicialmente por
  `updated_at DESC`, e headers alternáveis em ASC/DESC.
- O header contextual foi compactado e alinhado ao topbar desde o primeiro pixel de scroll.
- O retorno do batch manual de preços foi normalizado para JSON simples na Server Action, com
  correlação nos logs técnicos, e o CTA passou a “Salvar preços”.
- O workspace de Policies ganhou feedback após persistência, badges traduzidos de status/uso,
  ações alinhadas e matriz com exatamente uma linha vazia útil ao final.
- Publicação múltipla e DELETE físico de Policy foram mantidos pendentes por exigirem novas RPCs
  administrativas atômicas e auditáveis.

## Sprint 9G.4 — Offers draft com vigência aberta

- `commercial_offers.valid_to` passa a aceitar `NULL` para drafts; batch e substituição derivam o
  menor fim disponível ou mantêm a Offer aberta quando Policies e MSRP são abertos.
- Duplicidade de draft usa comparação NULL-safe e a aplicação identifica a linha quando uma Offer
  idêntica já existe.
- A publicação de Offer aberta permanece explicitamente bloqueada até definição do seu lifecycle.
- A UX exibe vigência aberta, usa “Salvar ofertas” e comunica sucesso ou erro com correlação.
- Checkpoint das Sprints 9G–9G.4 fechado após validação manual em Staging; Produção permaneceu sem as
  migrations desta rodada. Refinamentos da UX para a operação mensal ficam para a próxima etapa.

# Unreleased

- Adiciona o núcleo determinístico e somente leitura do dry-run da matriz de veículos/specs, com transpose por código, parsing conservador, matching normalizado, relatório e testes.

## 2026-12-11 · Reconciliação global do Budget Control

- Prepara o cálculo por chave pela janela operacional da 28A e bloqueia admissões QA pelos RPCs legados sem a política vigente após o corte.

- Prepara a autorização de lote Price, valida os hashes de contagem e geração e encerra o escopo com pausa automática.


## Sprint 28 — compatibilidade de identidade progressiva (QA)

Worker baseado no SHA publicado e7f74244, preservando os especialistas atuais. Leitura
canônica exclui o registro histórico sem versão e aceita origem administrativa sem
fabricar finding. Produtos legados continuam contexto, sem valer como MMV confirmado
quando o catálogo canônico está disponível. Persistência compartilhada e migração são
entregues na branch fix/s28-canonical-identity-pipeline (ADR-028).

Typecheck: 9 tarefas aprovadas; build raiz aprovado. Regressões focadas do adaptador
(16 testes) e novo contrato canônico (2 testes) aprovados. Suíte geral: 1628 aprovados,
11 falhas (incluindo timeout). Lint geral: 7 erros em arquivos fora deste diff; format
geral: 404 arquivos com divergências. Esses checks foram executados e não estão verdes.
Inspeção visual e aceite operacional PENDENTES. Sem alteração em Production/Legacy,
Flight 696, Gate, frequência, orçamento ou execução manual de jobs pagos.

Deploy QA 87701bb0 / 66881fa8: SUCCESS. Regressões downstream adicionais:
28 testes de domínio e 24 testes de jobs aprovados. Web eb24f3e3 também publicado
em QA. Recibos finais e plano visual na branch de pipeline, sem aceite completo.
- QA · 28/12/2026 · FIPE discovery: aliases numéricos de modelo, descrições
  elétricas genéricas revisáveis e investigação por código preservando input,
  operador e controles existentes. Watcher NEW_VERSION ganha handoff idempotente
  para releitura oficial e Revisões MMV, sem inferir MY de datas de lançamento.
  Validação oficial FIPE automatizada e aceite operacional seguem PENDENTES.
  Diagnóstico, limites e rollback: docs/agents/S28_FIPE_DISCOVERY_RECOVERY.md.
- QA · 28/12/2026 · Fluxo FIPE assistido com referência atribuída ao operador,
  observações de valuation separadas de MSRP, admissão de solicitação durante
  slot ocupado e continuidade por código sem exclusividade entre MMVs. Handoff
  Watcher aceita fontes oficiais adicionais sob raiz aprovada. Execução real
  produziu candidato revisável Ora 05/MY2027; nenhuma decisão foi inventada.
- QA · 28/12/2026 · Entrega FIPE/Watcher publicada e exercitada com dados reais:
  um candidato FIPE revisável e um finding BEV45. Regressão transacional comprovou
  reuso do produto 1173/MY2027 e replanejamento independente de Spec/Price, sem
  confirmar decisão do operador. Recibos em docs/agents/receipts/S28_FIPE_RECOVERY_QA.json.
- QA · 29/12/2026: gate universal admite somente revisões com decisão de negócio executável; lacunas permanecem rastreáveis e voltam à investigação existente. Reavaliação após recibo concluído, um caso por chamada e checksums gerados preservam integridade e latência. Fonte/valor/MY/condições/vigência e safeguards financeiros preservados. Spec alias multimarcas condicionado à prova oficial aplicável. Relatório: docs/agents/UNIVERSAL_ACTIONABLE_REVIEW_QA.md.
- QA · 30/12/2026: contratos privados de recuperação/saúde do Watcher e fachada incremental; recuperação histórica auditada, zero alteração em preços e política 696. docs/agents/WATCHER_RECOVERY_DATABASE_QA.md.
- QA · 30/12/2026: claim legado da IA Watcher recusa execução sem preflight financeiro global compatível, independentemente da flag do serviço. Coleta RSS preservada; SQL real e rollback ensaiados, sem novos gastos ou alteração de histórico. Integração financeira permanece pendente.
- QA · 30/12/2026: Watcher integrado ao flight-paid do Worker existente, com reserva global, gate por hash, usage real e UNKNOWN; claim antigo continua bloqueado. Consumer drena até quatro jobs e coleta tem prioridade. Todos os 52 produtos recebem diagnóstico por etapa. Política 701 intacta; parecer final depende da janela natural de 18h BRT. docs/agents/SPRINT_28_FINAL_ACCEPTANCE_QA.md.
