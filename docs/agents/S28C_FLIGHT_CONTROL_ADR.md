# ADR — Flight Control e integração operacional 28C

## 2026-12-13 — Sprint 28D: switches operacionais diretos

O estado permanece nas revisões de política existentes. A UX principal expõe
somente agentes e marcas; saves são imediatos, autenticados e auditados. Não há
aprovação por switch. Configuração granular explícita continua no backend e no
estado resumido, mas defaults antigos de modo/matriz não tornam um novo ON inócuo.
`agentControls` substitui a lista concorrente de admissão `enabledStages`.

O claim considera somente trabalho efetivamente elegível para decidir se pode
planejar outro objeto. Revisões downstream não bloqueiam a identidade FIPE.
Brand determinístico reutiliza SOURCE_MONITOR com hash/freshness, preservando
eventos e impedindo pesquisa paga implícita. Orçamento, fila e Worker existentes
permanecem; não foi criado motor paralelo. Evidências e limitações em
`S28D_POLICY_ORCHESTRATION.md`. Implantado em QA no c?digo `97f7c80a`;
piloto real confirmou OFF bloqueando e ON despachando um SOURCE_MONITOR,
com reaproveitamento dos tr?s MY existentes. Encerrado na revis?o 126,
DISABLED/pausada e Gate OFF. A prova via API n?o substitui homologa??o visual.

## 2026-12-13 — Política por marca e retomada no dispatcher existente

Decisão: reutilizar `qa_execution_policy_revisions.profiles` para a configuração
marca × agente e o latch `qa_budget_policy.enabled` para o Global AI Gate. Não
criar estado administrativo concorrente, tabela de fila ou segundo orquestrador.
Novas marcas são descobertas por projeção das fontes/catálogo e entram desabilitadas.
Watch é perfil de execução determinística, distinto de SHADOW. A precedência é
global/pausa → marca → agente → marca × agente → dependências → admissão financeira.
Os tetos do Soft Launch são revalidados na UI, aplicação, RPC e startup.

A retomada compara checkpoints dos parents no poll existente do Worker. Decisões,
evidências e configurações relevantes reavaliam apenas os MMVs afetados. O mesmo
materializador mantém deduplicação, locks, orçamento e limites de transporte. A
extração Spec não espera revisões independentes de preço ou mapeamentos técnicos;
aplicabilidade inequívoca continua sendo responsabilidade dos agentes, conforme
o esclarecimento de produto posterior às notas históricas abaixo.

Consequências: a migração integra o Worker implantado sem substituir seus transportes;
contratos pagos ausentes continuam bloqueantes. Não se demonstra autonomia real
com fixtures simuladas. Capturas autenticadas permanecem PENDENTE por indisponibilidade
e interrupção do Computer Use. Auditoria e evidências completas em
`S28C_FLIGHT_CONTROL_AUTONOMY.md`.

## 2026-12-12 — Integração das decisões na fila de Revisões

SPEC_SOURCE_VALIDITY é projetado a partir dos casos, validades, documentos e
decisões existentes, na mesma fila e drawer de `/admin/agents`. A antiga rota
dedicada redireciona para o filtro de Specs. PDFs oficiais abrem em nova aba;
não existe visualizador PDF reutilizável na UX atual. Cada vínculo verifica
produto, MMV, MY, origem, captura, documento, hash e revisão antes de habilitar
decisão. A decisão continua na RPC autenticada existente, que audita e
replaneja o escopo afetado.

Findings Price preservam sua identidade congelada. O adapter resolve nomes e
ano-modelo canônicos e a projeção exibe o valor proposto em BRL. Para impedir
aprovação sem publicação, uma função transacional compõe os mecanismos de
revisão e publicação já existentes. Ela usa a sessão real, verifica fingerprint,
última revisão, produto/MMV/MY e preço corrente, exige vigência explícita e
serializa publicação pelo lock canônico. Rejeitar/adiar não publica preços.
Não se adicionam fila, orquestrador, controles financeiros ou aprovações por job.

Testes de decisão usam RPCs simuladas e não aprovam casos reais em nome do
operador. A confirmação de aplicação e extração real após aprovação depende
da decisão legítima do operador; inspeção visual não equivale a essa decisão.

O [contrato de edição operacional](S28C_FLIGHT_OPERATIONAL_POLICY.md) registra a semântica do gate, a revisão imutável e os pré-requisitos para habilitar escrita em QA.

A [revisão UX v2](S28C_FLIGHT_CONTROL_UX_V2.md) detalha as fontes, a semântica dos handoffs e as limitações dos contratos somente leitura.

## Auditoria

A análise local partiu do SHA da Web QA `6c3bbd817f2e13421ecf70590642550052bbe575`. A rota dedicada delegava à aba Flight Control de `/admin/agents`, que reunia indicadores, handoffs, orçamento, Agent Jobs, histórico e lançador. A tela e os formulários de Revisões usam a rota existente com seus filtros e paginação. O servidor verifica o usuário autenticado, perfil ativo e permissões de Agents. O acesso às operações de política requer papel Admin/Master e a RPC reconfirma a autorização.

A consulta somente leitura de 09/12/2026 ao projeto QA confirmou revisão 1, DISABLED, pausa ativa, orçamento de admissão desabilitado e registros OFF de Worker, Watcher e Web na revisão 1. O perfil `brandPlanner` e a RPC `qa_s28b_stage_proposal` estavam ausentes. A amostra tinha 20 MMVs ativos, Ford 9, Jeep 5, GWM 3, Kia 2 e Leapmotor 1. A projeção de cobertura de specs não tinha linhas. A inspeção visual autenticada da página em QA permanece pendente.

## Arquitetura de informação

| Área | Contratos e componentes |
| --- | --- |
| Visão geral | Resumo operacional e handoffs existentes. Política e decisões registradas no gate 28A. |
| Orquestração | Leituras canônicas, recibos de elegibilidade do materializador 28B, Agent Jobs e histórico existentes. |
| Catálogo | MMV/MY canônico, FIPE, preço público, specs válidas, fontes verificadas e elegibilidade por etapa. |
| Orçamento | Limites persistidos 28A e painel financeiro existente com reservas, consumo registrado e conciliações. |
| Políticas | Limites vigentes, revisão, estado do gate, controles com RPC e lançador existentes. |
| Exceções | Falhas recentes, handoffs, decisões do gate e links para conciliações e Revisões. |

A paginação limita a leitura a dez MMVs por página. A interface usa os recibos por escopo quando o perfil 28B estiver configurado. O estado de uma proposta permanece separado de um job real. Cada job mantém o vínculo a seu run na fila existente. O gate exibido deriva da revisão vigente. Decisões gravadas pelo gate são evidências históricas identificadas pela revisão. O carregamento das áreas não chama a RPC de envio.

A completude usa IDs válidos de specs por produto canônico e reutiliza o cálculo do catálogo da 28B. Sem inventário completo e aplicável, o denominador e a porcentagem permanecem indisponíveis. A existência de uma fonte verificada é exibida separadamente da existência desse inventário. Preço público ausente após leitura bem-sucedida é um gap comprovado. Elegibilidade FIPE sem execução é processamento pendente. Um vínculo FIPE em revisão, identidade ambígua ou restrição operacional aparece como bloqueio.

## Escrita e lacunas

A escrita exige o projeto QA exato, `QA_FLIGHT_POLICY_WRITES=true`, papel e sessão autenticados, revisão esperada e justificativa. O servidor usa a identidade verificada. As RPCs `qa_s28_pause_admissions` e `qa_s28b_record_planner_policy` mantêm o lock, verificação de revisão e auditoria existentes. A edição de prioridades, idade e lote depende da API 28B homologada e de política pausada. Ela persiste uma revisão em SHADOW pausado. O sinalizador permanece desabilitado por padrão.

Os tetos, slots e perfis vigentes são somente leitura nesta entrega. Edição de tetos, reserva máxima, modelo, tokens, pesos, retries, timeouts, backoff e transições de ativação requer comprovação do contrato de escrita e do consumo pela execução em cada agente. A cobertura de backlog de Watcher/Brand/MMV ainda depende dos handoffs existentes. A interface apresenta a elegibilidade MMV/MY para FIPE, MY, Spec e Price. A correlação com jobs recentes usa escopo e versão da evidência. A ordenação completa do planner, a validação da correlação em QA e a classificação de bloqueio financeiro por proposta dependem dos contratos 28B publicados.

## Homologação QA

A [validação de UX](S28C_FLIGHT_CONTROL_UX_VALIDATION.md) registra os dados usados no replay local e detalha a configuração somente leitura.

1. Abrir as seis áreas com Admin e Master e conferir bloqueio para perfil sem permissão. Validar navegação por teclado, mobile, URLs legadas e o fluxo original de Revisões.
2. Conferir a revisão, os limites, o estado OFF e as provas registradas pelas três identidades. Comparar os 20 MMVs com o snapshot QA e verificar estados de erro e ausência. Usar somente leituras.
3. Validar a disponibilidade do perfil e dos RPCs 28B em ambiente autorizado. Comparar propostas por escopo, decisões de revisão, estados de jobs e pendências financeiras; verificar precisão da cobertura de catálogo.
4. Testar concorrência de edição e revisão desatualizada em banco descartável, com dois operadores e registro de auditoria. Manter a edição QA desabilitada até autorização específica e evidência de consumo.
5. Manter NO-GO para ativação ou dispatch supervisionado até que as lacunas de contratos, dados e homologação estejam resolvidas.

A publicação autorizada da v2 parte da Web QA em 22887eafd934fd09eed4d4c82fb52ce1443c1cc6, usa branch própria e preserva as verificações de startup e as flags desabilitadas.

A edição operacional usa QA_FLIGHT_OPERATIONAL_POLICY_WRITES. Manter a flag legada QA_FLIGHT_POLICY_WRITES e o lançador fechados. O startup confirma identidade de QA, SHA, revisão efetiva, envelope financeiro e trava de admissão antes de iniciar a Web.

O envelope administrativo pertence à constraint da tabela de revisões. Startup e sliders mantêm contratos separados. O gravador de perfil copia a política financeira vigente.

Os controles individuais e a autorização determinística de escopo único usam a mesma revisão de política. O fluxo de aprovação e o tratamento da fila estão no [contrato de controles individuais e FIPE](S28_INDIVIDUAL_CONTROLS_FIPE.md).
