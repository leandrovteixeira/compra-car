# Planner V2 — M4.2A: prontidão operacional em QA

**31/12/2026. Preparação instalada; certificação operacional parcial. Parecer M4.2B: NO-GO.** V1 permanece autoridade V1/epoch 1/revision 1. Não houve DRAINING, cutover, despacho, send ou reserva V2. Política 701 e UX preservadas. Production e Legacy intocados.

Referências: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [M4.1](PLANNER_V2_M41_QA.md), [plano de corte](PLANNER_V2_M42_CUTOVER_PLAN.md). Esta fase implementa o kernel inativo e seus transportes; não conecta um controlador V2 à operação. Os bloqueios abaixo são condições de certificação, não autorização para executar M4.2B.

## Implementação e contratos

- [Migration de prontidão](../../supabase/migrations/20261231215820_qa_planner_v2_m42a_readiness.sql): fábrica, preparação somente leitura, claim dedicado, leases exatos, finalização e recuperação. A função privada `assert_operational` recusa incondicionalmente execução com `M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN`. Não existe configuração ou grant de serviço capaz de habilitá-la. A constraint de autoridade continua proibindo V2/DRAINING.
- `job_bindings` vincula obrigação/revisão, work_key, tentativa, epoch, escopo canônico, capability/contrato, revisões de fatos/evidência, política, payload congelado e recibo à fila existente. FK diferida garante atomicidade vínculo/job; unicidade de work_key/tentativa e lock da obrigação garantem idempotência. Alteração/exclusão de vínculo é recusada. Não é outro Planner nem ledger financeiro.
- A fábrica constrói o pedido a partir da obrigação READY. Não recebe payload arbitrário do chamador. Valida revisão, política, escopo atual e fronteira de eventos. Eventos de execução dos próprios jobs vinculados não invalidam seus fatos canônicos; os demais fatos pendentes exigem reconciliação. A guarda é conservadora e global: não é uma certificação de reconciliação incremental por entidade.
- Admissão reutiliza `qa_runtime_job_contract`, incluindo política por marca/agente, agenda, concorrência e capability. Somente o contrato certificado `ENTITY_SOURCE_RESEARCH@V1`, ZERO_PROVIDER, produz payload nesta versão. Builders pagos e demais contratos são recusados explicitamente. Não se usa preço de orçamento local como autorização financeira.
- Claim lê apenas jobs com vínculo admitido, usa o mesmo advisory lock global V1 e considera jobs/Watcher RUNNING. Seleção limitada a quatro antes da avaliação pesada, ordenada pela marca menos recentemente atendida e FIFO dentro da marca. Não chama poll, Planner V1, ticks ou producers legados. Revalida obrigação, política, fatos, capability e agenda no claim.
- Lease de 90 segundos vincula token, boot, SHA, epoch e claimed_at. A renovação não descobre/adota epoch novo. Finalização requer o checkpoint do executor existente, revalida seu contrato e registra resultado **sem satisfazer cobertura por COMPLETED**. Repetição da finalização pelo mesmo proprietário devolve o recibo.
- Crash sem exposição financeira permite retry ZERO_PROVIDER com atraso de 60 segundos e no máximo três tentativas. Qualquer reserva, autorização ou send prévio exige reconciliação e impede replay automático. Não se reinicializa claimed_at de job histórico nem se converte UNKNOWN em zero.
- [Adapter preparado](../../packages/adapter-supabase/src/planner-v2-readiness.ts), exportado em entrada própria, sem import por serviços em execução. Não há fallback para claim V1 se V2 for recusado. Erros expõem somente códigos de contrato; não retornam payloads privados.

As fronteiras físicas de jobs reconhecem vínculos V2 somente mediante a guarda ainda fechada; os producers V1 continuam V1-only. O caminho original de jobs não vinculados, as validações de integridade, a publicação e o settlement financeiro anterior foram preservados. A fábrica não publica dados ou gera findings.

## Causa raiz operacional corrigida

O Consumer estava CRASHED com `WATCHER_CONSUMER_CLAIM_FAILED`. Uma chamada com a role real `service_role`, em transação revertida, reproduziu **42501: permission denied for schema bootsy_authority**. A M4.1 inseriu referência direta ao schema privado em roots SECURITY INVOKER. Testes administrativos/definer não cobriram essa fronteira.

A [migration 214149](../../supabase/migrations/20261231214149_qa_planner_v2_m42a_invoker_boundary.sql) substituiu o acesso direto nos 93 guards de entrada por `public.qa_planner_assert_v1`, ponte SECURITY DEFINER, search_path vazio e EXECUTE somente para serviço/owner. Os 68 roots invoker conservaram seus privilégios originais; não foram convertidos em definer. O schema privado continua sem USAGE para service_role. Os corpos são comparados ao hash registrado antes da substituição, e o inventário é atualizado atomicamente.

Resultado real: janela Watcher `2026-12-31T21:00:00Z` (18h BRT), job `c0526076-0ab9-40b1-aa92-cc8114003027`, claim 21:42:12.560729Z, COMPLETED 21:42:16.857658Z, sem erro. O Consumer utiliza o mesmo SHA; a execução não gerou chamada paga de demonstração. Conclusão do intake não comprova cobertura de candidatos ou execução AI.

## Serviços e fronteiras

Inventário real no projeto Railway QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. Seu ambiente interno chamado production é o ambiente do projeto QA.

| Serviço | SHA efetivo | Estado observado | Certificação M4.2A / limite |
| --- | --- | --- | --- |
| Web | `07ac5427f750c586ac86377d63cf149419652ff6` | SUCCESS; GET /api/health 200 | Roots/ACLs DB preservados; sem nova UX/deploy. Fluxos autenticados completos não repetidos nesta fase. |
| Worker | `3a3a020cf121a3e7381c645aa7a22ecd771f19ac` | SUCCESS; heartbeat atual | Executa V1 e anuncia pesquisa por entidade. Adapter de execução V2 preparado, sem ligação ao poll ativo. Timeout V1 abaixo impede homologação irrestrita. |
| Scheduler | `54471b2cfa40ef15d537f0d94cc99acc9bdb9454` | SUCCESS | Janela natural e fronteira de enqueue V1 preservadas; nenhum produtor V2 ativado. |
| Consumer | `088acc7ad4f4e78a6d0d8b22c3a1a7e07ec5555c` | CRASHED → SUCCESS | Role real e janela concluída comprovam a recuperação do claim. Sem adoção automática de epoch. |
| AI Worker | `25448a1558325e7d65d12bab3ee3e133e2c59415` | SUCCESS, deployment de 09/12 | Inventário e fence servidor verificados. Não há execução V2 nem certificação atual de envio pago por esse runtime. |

[Recibo operacional](receipts/planner-v2-m42a-operational-qa.json) contém os deployments, 94 roots e nove triggers físicos de autoridade/vínculo. Há **93 ENTRY_FENCED**, um checkpoint APPEND_ONLY_SETTLEMENT e zero drift dos roots geridos. As fronteiras existentes incluem filas, source lease, reserva, autorização, permit e send ALLOWED/COUNT_ALLOWED. O novo trigger exige vínculo congelado/lease para jobs V2. O settlement anterior continua independente de nova autorização.

| Fronteira | Antes | Depois / comprovação |
| --- | --- | --- |
| Invoker → fence privado | Falha 42501 | Ponte restrita, invoker preservado, service_role sem USAGE privado; Consumer real recuperado |
| READY → job V2 | Ausente | Kernel transacional instalado e permanentemente fechado em M4.2A |
| Claim V2 | Ausente | Claim de vínculos admitidos, limitado, sem produtores V1; dois clientes concorrentes em isolamento |
| Escopo/work_key/capability/epoch | Sem vínculo de fábrica | Vínculo imutável e comparação no sink; replay por chave/tentativa |
| Leases V2 | Ausentes | Token/boot/SHA/epoch/claim exatos; crash/rollback/recovery ensaiados |
| Reserva/send pagos V2 | Não certificados | Continuam recusados; nenhum preflight substituído ou bypass financeiro |
| Execuções e UNKNOWN anteriores | Histórico V1 | Preservados; adoção operacional exige certificado específico, não inferido por status |

O verifier Railway do Consumer `5b962e94-99c2-4434-9e1f-97a0d3b63509` foi anexado e consultado, mas permaneceu ACTIVE sem primeiro resultado. Não é apresentado como PASS. A evidência independente é o recibo real do job concluído e o teste de role. A certificação automatizada Railway permanece PENDENTE.

## Cobertura e comparação de admissão

Leitura do ledger às 21:59:58Z: **586 obrigações persistidas**, incluindo recuperação; 988 eventos ainda sem recibo de reconciliação desse ledger. O snapshot atual foi reavaliado **offline** às 22:01:04Z pelo motor existente: **707 projeções, 541 owners canônicos**. Nenhum frame/obrigação foi sobrescrito por esta comparação.

| Marca | Obrigações persistidas | Estados divergentes do snapshot atual | Owners com builder de pesquisa certificado em isolamento |
| --- | ---: | ---: | ---: |
| BAIC | 31 | 1 | 14 |
| GWM | 146 | 10 | 53 |
| Jeep | 205 | 13 | 71 |
| Kia | 26 | 0 | 8 |
| Volkswagen | 162 | 6 | 60 |
| Recuperação financeira sem marca | 16 | 0 | 0 |

As **30 divergências** incluem vencimento de retry; não significam 30 veículos enriquecidos. As 206 capabilities de builder incluem MM, MMV, produtos/oportunidades quando suportados, e não equivalem a 206 jobs autorizados. Escopos BRAND/MMV_MY e demais executores continuam explícitos por contrato; não se transforma pesquisa em aplicação/publicação ou em produto fictício.

O snapshot atualizado apresenta READY 365, SATISFIED 201, WAITING_DEPENDENCY 86, WAITING_EVIDENCE 54 e WAITING_HUMAN 1, no denominador de projeções. Os sete contratos pagos históricos continuam terminais/no-replay; não autorizam nova execução por equivalência presumida.

A [matriz completa](receipts/planner-v2-m42a-comparison-qa.json) compara estado persistido, estado atual calculado, capability, recuperação, tentativas V1 de escopo exato e admissão V2 fechada. [SQL de leitura](../../packages/adapter-supabase/src/planner-v2-readiness-comparison.ts) e [CLI offline](../../scripts/agents/planner-v2-m42a-comparison-cli.ts) tornam a comparação reproduzível. Nove tentativas V1 foram correlacionadas por escopo exato; jobs genéricos de marca não foram adotados como se fossem tentativas de todos os veículos. Admissão cached V1 não prova elegibilidade atual nem lease válido.

Fairness, retries, agenda fechada, dois Workers, rollback de admissão/claim, finalização e recuperação foram exercitados em isolamento. A comparação operacional V1 × V2 em uma janela real continua proibida nesta fase, pois não existe despacho V2 autorizado.

## Finanças e recibos reais

| Invariante | 21:40:03Z | 22:01:48Z |
| --- | --- | --- |
| Política | 701 / `f26160bda3d7b48fdaa3f23a174b2f32` | igual |
| Catálogo products | `a11c3ff9c1fa3e7d352eced512c03123` | igual |
| Histórico de reservas | `07eb3c323de5b8023a7c610703b945ee` | igual |
| Reservas / UNKNOWN | 86 / 16 | 86 / 16 |
| Jobs globais V1 | 1245 | 1298, operação concorrente existente |
| Vínculos / leases / recibos V2 | ausentes | 0 / 0 / 0 |
| Sends / reservas operacionais V2 | 0 / 0 | 0 / 0 |

A diferença de jobs é atividade V1, não demonstração de sucesso V2. Nenhuma investigação paga foi disparada manualmente. Gate, USD 0,10/dia, USD 10/mês, budget por agente, preflight atômico, concorrência global um, atribuição real, reservas/UNKNOWN e dedupe continuam sob os contratos existentes. A certificação paga V2 não foi simulada como se fosse recibo real: os recibos reais aqui demonstram **preservação financeira e negação operacional**.

**Bloqueio observado:** log Worker às 22:00:19.392Z: `AGENT_JOB_CLAIM_FAILED sqlstate=57014 stage=PAID_PREFLIGHT reason=STATEMENT_TIMEOUT durationMs=8177`. O kernel V2 não chama esse preflight de planejamento V1; contudo a falha impede declarar a operação atual totalmente homologada. Não se aumentou timeout nem se contornou o preflight para ocultá-la. Diagnóstico de plano/limites/checkpoints e nova janela natural sem recorrência são necessários antes de GO.

## Testes, instalação e rollback

- **17 cenários PostgreSQL M4.2A passaram**, Docker PostgreSQL 17, rede desabilitada, sem conexão QA ou providers. [Recibo](receipts/planner-v2-m42a-postgres-tests.json). Usa definições reais de runtime admission, guard, política/agenda/heartbeat e contexto/checkpoint do executor, com dados de teste. Somente a guarda de autoridade futura é substituída **dentro do banco descartável**. A substituição não é migration implantável.
- **22 regressões M4.1 passaram**, incluindo settlement após epoch, UNKNOWN, produtores antigos e escopo imutável. [Recibo separado](receipts/planner-v2-m42a-m41-regression.json); o histórico anterior foi preservado.
- **Dois testes do adapter passaram**, incluindo recusa sem fallback V1 e sanitização de erros. Typecheck e build da raiz passaram. Lint/formatação dos arquivos M4.2A passaram.
- `pnpm lint` global continua com sete erros anteriores; `pnpm test` global continua com nove falhas anteriores no core (1746 passaram; Turbo interrompeu os pacotes seguintes). `format:check` final mantém os mesmos 399 arquivos da baseline após correção dirigida e remoção do snapshot temporário. Não se declara CI global verde. Node local 24.18.0, declarado 22.x; engines preservadas. [Recibo de validação](receipts/planner-v2-m42a-validation.json).
- QA real, role service_role: materialize/claim recusados antes de mutação, V1/1 aceito, schema privado sem USAGE. Rollback de prontidão executado em transação QA e revertido, restaurando os métodos V1, revogando RPCs novos e mantendo a ponte de permissões. Nenhum job V2 foi criado sequer nesse teste.
- Advisor de segurança: nenhum WARN/ERROR nos objetos novos; INFO de RLS sem políticas é intencional para tabelas privadas deny-by-default. [Orientação de funções/segurança](https://supabase.com/docs/guides/database/functions).

Migrations QA registradas, com arquivos locais alinhados ao timestamp servidor: `20261231214149` e `20261231215820`. Sem deploy Web/Worker/Scheduler/AI Worker nesta fase. O Consumer manteve o mesmo SHA e concluiu a janela após correção DB.

[Rollback de prontidão](../../scripts/agents/test/planner-v2-m42a-readiness-rollback.sql) só permite V1/epoch 1/revision 1 e tabelas de execução V2 vazias; confere hashes antes de restaurar os três guards, remove o novo trigger e revoga os RPCs. Conserva tabelas/recibos e a ponte invoker corrigida. Não diminui epoch nem apaga finanças/histórico. Não deve ser usado depois de um corte futuro.

## Checklist GO/NO-GO M4.2B

| Critério | Resultado / condição de recuperação |
| --- | --- |
| M4.2A não alterou autoridade/política/finanças | PASS: recibos reais e hashes |
| Fábrica ZERO_PROVIDER e claim sem Planner V1 | PASS em isolamento; fechados em QA |
| Scope, epoch, dedupe, concorrência e checkpoint | PASS nos contratos exercitados |
| Fronteira de role Consumer | Corrigida; execução real concluída; verifier Railway ainda PENDENTE |
| Builders de todos os agentes/capabilities | **NO-GO**: somente pesquisa por entidade possui builder; certificar demais contratos sem copiar payloads legados arbitrários |
| Preflight/reserva/send pagos sob V2 | **NO-GO**: não certificados; integrar fronteiras financeiras existentes com vínculo/epoch, provar crash/UNKNOWN sem chamadas artificiais |
| Leases V1 existentes e autorizações anteriores | **NO-GO para adoção automática**: inventário não basta; certificado exato ou disposição terminal/drenagem futura autorizada |
| Integração runtime V2 dos cinco serviços | **NO-GO**: inventário V1 realizado, adapter V2 preparado; wiring e homologação V2 ainda pendentes, especialmente AI Worker antigo |
| Ledger reconciliado na fronteira de corte | **NO-GO**: 988 eventos pendentes no recibo e 30 estados divergentes; consumir/reconciliar em lotes antes de qualquer admissão |
| Latência e recuperação da operação real | **NO-GO**: 57014 em PAID_PREFLIGHT V1 observado; corrigir causa e observar janela natural |
| CI global obrigatório verde | **NO-GO**: falhas anteriores discriminadas; resolver ou registrar aceite explícito de baseline antes do corte |
| Autorização de DRAINING/cutover | **NÃO CONCEDIDA**; esta entrega não a solicita nem executa |

Pendências não são convertidas em sucesso por volume de jobs, status SUCCESS de deploy ou ausência de gasto. Esta entrega fornece a preparação verificável e identifica precisamente o que ainda impede certificar a execução operacional completa do ledger.
