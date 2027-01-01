# Sprint 28C — Homologação local do Flight Control

## Método

O Playwright navega pela rota existente no Next.js local, com o AdminShell e o CSS do aplicativo. As leituras operacionais foram reproduzidas de um snapshot obtido no Supabase QA por consultas somente leitura em 09/12/2026. Identidades locais exercitam o middleware e o vínculo perfil/papel. A sessão real do Supabase Auth QA permanece fora deste teste. O replay rejeita escritas e o navegador bloqueia conexões externas.

## Integração por área

| Área | Fonte | Evidência |
| --- | --- | --- |
| Visão geral | Política, decisões do gate, findings, reviews, runs, jobs e Watcher | Revisão 1, DISABLED e pausada, registros OFF, zero jobs ativos e 482 findings sem decisão nas famílias exibidas. A leitura paginada cobre 1.089 findings. |
| Orquestração | Agent Jobs, runs e recibos de elegibilidade 28B | Jobs e histórico preservados. Perfil e RPC 28B ausentes em QA, com aviso explícito de indisponibilidade de propostas. |
| Catálogo | MMV, MY, FIPE, preço público, specs, fontes e revisões no escopo | 20 MMVs, seis vínculos de MY, seis mapeamentos FIPE, sete associações de specs e nenhum preço público vigente para os produtos no recorte. Cobertura percentual indisponível sem inventário aplicável confiável. |
| Orçamento | Política e RPC de snapshot financeiro | 29 orçamentos. 12 reservas UNKNOWN com US$ 18,440742 de exposição histórica. Limite da política separado do saldo por orçamento. |
| Políticas | Revisão e perfis persistidos | US$ 100/mês e US$ 3/dia globais, US$ 1/dia por agente, três slots globais e um por marca. Edição e lançamento desabilitados. |
| Exceções | Falhas recentes de Agent Jobs, handoffs, gate e destinos existentes | Bloqueio financeiro identificado pelo código do job. Sete handoffs na fila. Revisões e conciliações nas rotas existentes. |

A Visão geral apresenta findings sem decisão nas famílias exibidas. A fila de Revisões mantém suas regras de agrupamento e decisão. O Catálogo conta revisões explicitamente vinculadas ao MMV/MY, sem inferir identidade por similaridade textual.

## Configuração

| Parâmetro | Estado na interface | Contrato para edição |
| --- | --- | --- |
| Tetos globais mensal e diário e teto por agente | Somente leitura | Política e admissão 28A. Falta edição com validação, auditoria e comprovação dos limites efetivos. |
| Reserva máxima por job | Price compacto quando configurado | Permissão e reserva 28A para Price. Falta homologação por tipo de agente. |
| Modelo e tokens | Price compacto quando configurado | Perfil e envelope de Price. Falta homologar o consumo dos parâmetros editáveis por agente. |
| Limites de chamadas e pesquisas | Consumo observado na telemetria | Falta contrato de teto persistido e enforcement por agente. |
| Concorrência global e por marca | Somente leitura | Admissão 28A. Falta homologar edição com concorrência transacional. |
| Prioridades P0–P3, envelhecimento e lote | Edição implementada, desabilitada por padrão | Perfil 28B, revisão esperada, justificativa e Admin/Master. O consumo em QA depende da publicação da 28B. Pesos arbitrários seguem sem edição. |
| Retries, timeouts e backoff | Sem edição | O perfil 28B prevê tentativas e atraso de retry. Falta comprovar todos os consumidores e o contrato de timeout. |
| Global AI Gate | Somente leitura | O gate aplica a revisão vigente. A página consulta evidências gravadas. |
| Modos e pausa | Modos em leitura. Pausa implementada, desabilitada por padrão | RPC 28A com revisão e auditoria. Transições de ativação seguem indisponíveis na interface. |

## Correções e homologação

- Lançamento protegido também nas Server Actions. Edição e lançamento usam habilitações explícitas independentes, desabilitadas para a publicação somente leitura.
- Filtros por marca, modelo, versão e MY preservados na paginação. Datas e fontes de evidência exibidas no Catálogo.
- Filtros compactados em telas menores. Quando a 28B está indisponível, a Orquestração mostra um aviso único acima de jobs e execuções.
- Estados de carregamento, falha de leitura, lista vazia, indisponibilidade 28B e bloqueio financeiro apresentados nas áreas correspondentes.
- Contagem paginada de findings e propagação de falhas de consulta. O desenho, a sidebar e as rotas de Revisões permanecem os existentes.

O Playwright passou pelas seis áreas a 1440, 768 e 390 px, sem rolagem horizontal na página. Validou filtro e paginação do Catálogo, ordenação e expansão de Revisões, expansão de Orçamento, erro do RPC financeiro, carregamento, lista vazia e o diálogo do menu mobile com fechamento por Escape. Admin e Master locais visualizaram o protótipo sem controles de escrita. Public e visitante ficaram sem acesso ao workspace.

Passaram 15 testes focados, lint dos arquivos alterados, typecheck e build. A suíte ampla continua com falhas que também ocorrem no SHA original da Web QA. A comparação de falhas identificadas não apontou falhas novas.

GO para publicar em QA somente leitura, com edição e lançamento desabilitados. A homologação no ambiente publicado deve verificar a sessão real, leituras diretas e indisponibilidade 28B. Edição, lançamento, inferência e alterações de política permanecem fora desse procedimento.

## Integração Railway QA

A branch de integração parte do SHA efetivamente implantado, 6c3bbd817f2e13421ecf70590642550052bbe575. A publicação é restrita ao serviço Web do projeto Compra Car QA. O startup anterior fixava o SHA legado e registrava uma decisão no RPC do gate. A configuração da publicação confirma, por GET, a identidade QA e o estado financeiro e operacional antes de iniciar a Web. As habilitações de edição e lançamento precisam permanecer desativadas. A configuração anterior e seu deployment são a referência de recuperação.
