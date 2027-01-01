# Planner V2 — M4.2A.2: certificação para corte global

**Parecer: NO-GO para M4.2B.** Os nove contratos passaram nos ensaios transacionais isolados, mas isso não certifica um controlador operacional global. O runtime implantado ainda não materializa obrigações V2 autonomamente, sua reconciliação contínua é V1-only e os demais serviços não têm progressão positiva V2 homologada. A execução completa de CI revelou também bloqueios Web antes ocultos pela parada nos pacotes anteriores.

Auditoria em 31/12/2026 BRT / 01/01/2027 UTC. Referências: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [plano de corte](PLANNER_V2_M42_CUTOVER_PLAN.md), [M4.2A](PLANNER_V2_M42A_QA.md), [M4.2A.1](PLANNER_V2_M42A1_QA.md). [Proposta objetiva M4.2B](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md).

## Restrições preservadas

QA permanece V1/epoch 1/revision 1. A guarda operacional continua incondicionalmente fechada, hash `aa2550aa103ddfb5b358548255ba07f4`. Não houve DRAINING real, despacho, binding, lease operacional, reserva ou send V2. Nenhuma migration foi criada/aplicada nesta fase. As definições SQL novas em `test/fixtures` são usadas exclusivamente no PostgreSQL descartável sem rede.

Política 701: SUPERVISED, BAIC/GWM/Jeep/Kia/Volkswagen ON, Ford OFF, Watcher ON/autoRun OFF/4x, Generation Classifier OFF, USD 0,10/dia, USD 10/mês e concorrência global um. Não houve mudança de UX, aprovação/publicação automática, ativação de handoff ou alteração em Production/Legacy.

## Certificação dos nove contratos

[Recibo de 34 casos](receipts/planner-v2-m42a2-execution-postgres.json), [18 regressões](receipts/planner-v2-m42a2-regression-postgres.json), [harness](../../scripts/agents/planner-v2-m42a-postgres-test.ts) e [casos](../../scripts/agents/planner-v2-m42a2-certification.ts).

Reprodução a partir da raiz do monorepo, com Docker local e a imagem postgres:17 já disponível. Não usa URL/credencial de QA:

```powershell
$env:M42A1_EXECUTION_MIGRATION='20261231231756_qa_planner_v2_m42a1_execution_contracts.sql'
$env:M42A1_REQUEST_MIGRATION='20261231232441_qa_planner_v2_m42a1_request_fencing.sql'
$env:M42A1_READONLY_MIGRATION='20261231234836_qa_planner_v2_m42a1_readonly_request.sql'
$env:M42A2_CERTIFICATION='1'
pnpm --filter @compra-car/agents exec tsx planner-v2-m42a-postgres-test.ts
```

| Contrato | Casos | Fronteira certificada |
| --- | ---: | --- |
| ENTITY_SOURCE_RESEARCH@V1 | 1 | MM sem produto/MY → admissão → claim → checkpoint → outcome SOURCE_UNAVAILABLE → finalização, sem reserva e sem SATISFIED |
| existing-brand@V1 | 5 | Pedido oficial limitado, admissão/claim, preflight/reserva/Gate, settlement, UNKNOWN, crash, budget e drain |
| existing-mmv@V1 | 5 | Pesquisa por MM canônico, mesmos controles pagos, sem criação de produto fictício |
| existing-my@V1 | 5 | Escopo MMV, pedido vinculado à evidência, mesmos controles financeiros; sem inferir aplicação de MY |
| existing-fipe@V1 | 1 | Run do executor parallelum-v2 ligado a job/MMV/mercado/marca; resultado sem mapping não satisfaz cobertura |
| existing-price@V1 | 5 | Escopo de produto e evidência congelados, Gate e recuperação financeiros existentes |
| existing-spec@V1 | 5 | Mesmo ciclo financeiro, independente de Price, sem aplicação por conclusão do job |
| EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1 | 6 | Price pago nos cinco cenários; Spec research ZERO_PROVIDER com produto/MY canônicos existentes |
| EXISTING_DOMAIN_REVIEW@ACTIONABLE_REVIEW_V1 | 1 | Handoff humano reconhecido; materialização como job recusada. Reserva/send/claim automáticos não se aplicam |

Para cada contrato pago, os cinco cenários são: uso conhecido; resposta perdida; checkpoint seguido de crash; orçamento insuficiente; settlement durante DRAINING seguido de rollback com epoch novo. As cinco marcas participam. O contrato humano não foi artificialmente convertido em um executor automático: a aplicação da decisão continua no domínio e nas revisões existentes.

O harness usa os corpos reais de 29 funções de QA, incluindo preflight financeiro, reserva, autorização, Gate, atribuição de custo, fechamento e reconciliação, além de helpers reais de compatibilidade e conclusão. Não troca essas funções por retornos ALLOWED. Helpers legados fora dos ramos certificados falham explicitamente se forem alcançados. Os primeiros ensaios detectaram dependências ausentes da fixture; elas foram completadas com suas definições reais, sem mudar a produção das decisões financeiras.

As opções extraídas de fontes e o uso do provedor são **fixtures explícitas**. O builder oficial recompõe wire/hash/custo máximo para os pedidos de identidade. Cada cenário roda numa única sessão/transação e termina em rollback. O container não tem rede nem conexão de QA. Zero chamadas a provedor. Não se apresenta a fixture de uso como recibo de OpenAI ou a fonte `.invalid` como página oficial real.

O extrator de opções e a elegibilidade real dos produtores não são homologados por essa fixture. A leitura de `qa_s28j_options` em QA ainda mostra exigência de probe FIPE anterior no ramo de opções de MY. Esse produtor precisa de auditoria de dependência antes de afirmar a independência FIPE/MY da cadeia real; o teste financeiro positivo não remove nem certifica tal gate. A decisão/publicação humana também continua sujeita ao contrato de domínio, não executado automaticamente pelo ensaio. Essas limitações integram C3, não um PASS implícito de aplicação.

Resultado financeiro ensaiado: Gate ALLOWED uma vez e ALREADY_ATTEMPTED na repetição; uso simulado de 100 tokens de entrada e 10 de saída liquida USD 0,000056; resposta ausente mantém UNKNOWN/custo null; checkpoint sobrevive à perda da resposta; orçamento zero recusa admissão antes de criar binding/job. Nenhum desses resultados publica Price/Spec ou satisfaz cobertura por COMPLETED.

As 18 regressões adicionais cobrem concorrência global, dois Workers, rollback de admissão/claim, work_key imutável, replay, fatos novos, pré-produto, agenda fechada, token/boot/SHA/epoch exatos, roles e crash ZERO_PROVIDER. Não se somam esses testes a execuções reais como se fossem veículos enriquecidos.

## DRAINING, fencing e rollback em isolamento

Os cenários pagos ensaiaram V2/2 → DRAINING/3 → V1/4 exclusivamente no container. O CAS existente participa da alteração de epoch/revision; a mudança de estado é uma preparação isolada de ensaio, não a migration/API de transição futura. As constraints e a guarda do QA não foram abertas.

Requests V1/1 equivalentes aos produtores atuais de Web/authenticated, Worker/service_role, Scheduler/service_role, Consumer/service_role e AI Worker/service_role foram recusados durante DRAINING. O endpoint de settlement service-only aceitou o fechamento da autorização anterior; o token antigo continuou recusado após rollback para epoch novo. O saldo UNKNOWN não foi liberado e nenhum send foi repetido.

Isso comprova **fencing negativo e continuidade de settlement**. Não comprova que os cinco binários atuais conseguem produzir trabalho positivo sob V2. A distinção é requisito do parecer global.

## Bloqueios sistêmicos de corte

| ID | Evidência | Impacto | Recuperação exigida |
| --- | --- | --- | --- |
| C1 | `agent-job-worker.ts` chama `plannerV2.claim`, register/renew/finish; não chama `materialize`. A fábrica existe no adapter, sem consumidor operacional | Trocar autoridade pode deixar READY sem despacho | Ligar o único controlador do ledger ao Worker existente; ensaiar alteração real → obrigação → admissão automática → execução, sem um segundo Planner |
| C2 | Timer `PlannerContinuousShadow` condicionado a V1; `normalizePlannerV2M41` exige authority=V1; frame M3 declara V1 | Novos fatos deixam de convergir após troca de autoridade | Certificar um contrato de leitura/reconciliação ativo e versionado para V2 e replay durante o corte, mantendo a guarda QA fechada na preparação |
| C3 | Scheduler efetivo usa RECOVERY_V1/qa_watcher_schedule_tick; Consumer reivindica watcher_schedule_jobs V1; Web efetiva não emite token de epoch; AI legado permanece pausado | Fence funciona, mas intake e comandos manuais podem ficar parados em V2/rollback | Separar produção de fatos autorizada de produção de execução; homologar os adapters positivos dos cinco serviços e suas roles com epoch explícito |
| C4 | Binários antigos sem configuração de epoch são V1/1 para sempre | Rollback para epoch novo não pode simplesmente restaurar imagem V1/1 antiga | Preparar imagens de rollback compatíveis com epoch explícito; nunca reduzir epoch ou adotar o atual silenciosamente |
| C5 | CI agora alcança Web: 52 falhas de testes; lint falha por warnings; passivo de formatação | Não há baseline global verde nem aceitação dos riscos Web/revisões | Auditar os 52 casos antes do corte; corrigir causas de risco e registrar decisões sobre passivo sem apagar/suspender testes |

C1–C4 são lacunas de integração demonstradas por código/configuração efetivos. A certificação de kernels não as resolve. Não foi introduzido um novo controlador para contornar esse achado durante uma fase de certificação.

## Auditoria dos nove testes históricos

| Caso | Diagnóstico | Ação e risco de corte |
| --- | --- | --- |
| Administrative specs | Expectativa ignorava formatação pt-BR com agrupamento | Fixture espera `4.424`; valor numérico e parser permanecem. Sem mudança de UX/unidade |
| Brand replay | Health-check omitia identidade canônica/alias ativo; drift era correto | Fixture fornece identidade/VW. Runtime não passa a considerar identidade ausente como saudável |
| Body/model | Esperava inferir modelo por descritor genérico Sedan, recusado pelo contrato atual | Mantida recusa; acrescentado caso distinto Sportback somente para revisão. Sem split automático |
| Model-only MMV | Esperava throw de um projetor que hoje admite versão comercial sem nome | Testa projeção null sem nome inventado; não concede aplicação nem dispensa evidência/revisão |
| MMV mapper | Teste procurava título com prefixo de modelo já removido da versão canônica | Busca pelo subject canônico, mantendo quatro associações e um MMV |
| Benchmark Jeep | Ground truth e resultado usavam normalizações diferentes, indicando falsamente zero matches | Métrica usa normalização compartilhada; continua exigindo ID MMV exato, 13 identidades, sem contar linhas de MY como MMVs |
| Official label | Expectativa exigia espaços externos já normalizados no candidato | Preserva casing e prova que a entrada capturada não foi mutada; nenhum label comercial foi inventado |
| Price cache | Regex escapada duas vezes rejeitava valores válidos e reabria fallback AI | **Causa real de risco financeiro corrigida genericamente**; teste de cache permanece sem chamada de reconciliação |
| Unknown variant | Teste esperava UNKNOWN como versão comercial | Mantida uma variante resolvida; warning/evidência insuficiente continuam rastreáveis |

A correção de preço expôs um segundo problema real: `bônus promocional de R$ …` não era reconhecido pelo padrão de bônus. O padrão foi ampliado sem tratar bônus como MSRP nem inferir bônus condicionado. Os testes de preço válido, cache, bônus e condições passaram. Apenas essas duas linhas de runtime foram publicadas no Worker QA: commit `bf2d805e0ce8b60c0d0c78a2628ac309c0172506`.

Os sete erros iniciais de lint eram: variável não usada (1), dois imports inline de tipo (2), helper não usado (1) e três parâmetros não usados de fixture (3). Foram corrigidos sem desativar regras. A suíte completa revelou mais imports de tipo e fixtures incompletas nos pacotes posteriores; foram corrigidos mecanicamente, com typecheck e testes. Generation Classifier continuou OFF. O sandbox de engenharia passou a retornar caminhos de auditoria com `/` em Windows, preservando suas verificações de fronteira e hash.

Nenhum teste foi removido/skipado para obter sucesso. [Recibo de CI](receipts/planner-v2-m42a2-ci-audit.json): core 1.758/1.758; OpenAI 198/198; Supabase 320 passando/3 skips existentes; agents 538/538; pricing dry-run 71/71. Web 702 passando, **52 falhando**, 16 skips existentes. Typecheck (nove pacotes) e build passaram. Lint chegou até Web e falhou por max-warnings=0. Formatação global continua com passivo registrado no recibo. Os arquivos novos da certificação foram formatados.

Não havia execução Web completa na linha de base anterior: essas 52 falhas foram reveladas ao remover a parada inicial no core. Não são automaticamente classificadas como históricas/inofensivas ou atribuídas a este patch. Incluem projeção de revisões, identidade, catálogo/autorização e estrutura de componentes; exigem auditoria própria antes de GO. Não houve deploy Web para adaptar a aplicação às expectativas de testes.

## Passivos com dono e recuperação

[Matriz por registro](receipts/planner-v2-m42a2-historical-liabilities-qa.json):

- **16 UNKNOWN**: todos com obrigação RECONCILE_FINANCIAL_EXPOSURE, estado RECONCILIATION_REQUIRED e recuperação financeira. Somatório histórico reservado USD 18,451894, não consumo novo desta fase. Não foi redefinido o baseline financeiro, inferido custo zero ou liberado saldo. Recibo externo verificável permanece condição de reconciliação; nenhum replay pago automático.
- **Sete handoffs**: dispatch_enabled=false, todos com obrigação RECOVER_LEGACY_HANDOFF e WAITING_POLICY. A condição é decisão explícita de política/aposentadoria, nunca ativação implícita no corte.
- **Revisões sem associação**: 22 obrigações persistidas de associação, 21 no frame corrente; a restante tem disposição de escopo histórica, sem apagar seu ID. [Disposição por ID](receipts/planner-v2-m42a2-review-dispositions-qa.json). Recuperação exige identidade canônica/evidência e reavaliação; nenhuma decisão foi fabricada ou arquivada para ocultar bloqueio.

Esses passivos não devem ser confundidos com execuções vivas adotáveis. O corte precisa preservar a quarentena e o orçamento existente, sem satisfazer obrigações por checkpoint ou job COMPLETED.

## Estabilidade efetiva e recibos reais QA

| Serviço | Versão/configuração observada | Evidência / limite |
| --- | --- | --- |
| Worker | bf2d805e, deployment 01d4180a-a362-4460-a621-c319d749e5de, uma réplica | SUCCESS; startup Gate negado sem provedor; heartbeat e ciclo shadow real depois do deploy |
| Web | 07ac5427, deployment ff031db2-fb51-44f3-a90c-8e4f05fb27ac | Health HTTP 200; não prova aprovação/publicação autenticada ponta a ponta |
| Scheduler | 54471b2c, RECOVERY_V1, cron */5 | Recibo real às 00:35:32Z: WAITING_SCHEDULE, inserted=0, aiCalls=0, próxima janela 03:00Z; configuração escolhida preservada |
| Consumer | 088acc7a, --once, cron */5 | Inícios naturais observados 00:10/15/20/25Z, sem job pendente. Nenhum disparo artificial para demonstrar ingestão |
| AI Worker legado | 25448a15, automation=false, processo standby | SUCCESS/pausado; não representa execução AI ativa V2. WATCHER_FLIGHT_V1 está no Worker principal e sujeito ao Gate/orçamento |

Verifier Worker `e1595936-f0a2-4fde-83db-17d275c60964`: VERIFIED, zero falhas de startup/claim/shadow/57014 em 120s, 25 linhas. Verifier Web `f8d0bd04-6825-4d2f-b805-2c1d4f6f7a32`: VERIFIED, GET /api/health 200 em 181ms. Não se usa ausência de logs como prova isolada de saúde.

O ciclo real `af3a0a29` capturou às 00:33:03Z e concluiu às 00:36:39Z, consumindo os três eventos do deploy sem dispatcher V2. Amostra final 00:37:33Z: zero pendências, zero projectionDrift, zero rootDrift nos 96 roots; zero bindings/leases/dispatchReceipts V2. Política, catálogo e finanças mantêm os hashes da M4.2A.1. [Recibo operacional](receipts/planner-v2-m42a2-operational-qa.json).

## Checklist final

| Critério | Estado |
| --- | --- |
| Nove contratos: fronteiras transacionais, financeiro e falhas isoladas | PASS, 34 casos, com limites explícitos de fixtures/domínio humano |
| Regressões de concorrência/fencing/replay/pré-produto | PASS, 18 casos |
| Fencing negativo dos cinco protocolos/roles, settlement e epoch novo no rollback | PASS em isolamento; não autoriza transição QA |
| Auditoria dos nove testes/sete erros iniciais | Concluída; causas reais corrigidas, expectativas desatualizadas justificadas |
| Integridade/controle financeiro/política/Legacy/Production | Preservados; sem execução financeira V2 no QA |
| Saúde atual dos serviços em V1 | Verificada nos limites acima; próxima ingestão/AI depende de janela e orçamento legítimos |
| Controlador global V2 e reconciliação autônoma após mudança de autoridade | **NO-GO C1/C2** |
| Caminhos positivos dos cinco serviços, fatos manuais e imagem de rollback em epoch novo | **NO-GO C3/C4** |
| CI global e riscos Web integralmente resolvidos/aceitos | **NO-GO C5** |
| Executar DRAINING/M4.2B/cutover agora | **NÃO AUTORIZADO; NÃO EXECUTADO** |

Não há PASS global. A proposta M4.2B contém condições de entrada objetivas e deve ser reavaliada após eliminar C1–C5. Nenhuma aprovação de corte é solicitada com essas condições abertas.
