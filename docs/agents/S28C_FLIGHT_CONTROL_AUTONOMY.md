# Sprint 28C — Flight Control e execução incremental em QA

Data: 13/12/2026. Branch: `feat/s28c-flight-control-autonomy`.

## Auditoria e decisão de integração

A Web QA usava `c4e942bd` (deployment `8594b7d3-3f04-484b-b414-300783af3b0b`); o Worker compartilhado usa `43034738` (deployment `0da539fb-d633-4b97-80a8-a7e8d0e3bf17`). As branches divergiram em contratos e transportes, além dos agentes. Uma tentativa de merge foi abortada sem deixar conflitos. A integração preserva os dois runtimes e altera os pontos existentes de política, materialização e claim no Supabase QA. O planner puro existente da branch do Worker foi incorporado à branch Web para a regressão determinística, sem substituir o Worker implantado.

Já existiam `agent_jobs`, dispatcher transacional, locks de admissão, revisões append-only de política, oito switches, orçamento e reservas, contratos de proposta, fingerprints por evidência, recibos de revisão e extração Spec recuperável. A fila de Revisões continua sendo a única superfície de decisão humana. Não foram criadas filas, ledgers, agentes ou motores de execução.

As lacunas eram: barra global em todas as abas; justificativa obrigatória; modos operacionais indisponíveis na UX; configuração apenas global por agente; Orquestração repetindo propostas do catálogo e listas distintas de jobs/runs; Exceções tratando todo FAILED/BLOCKED como intervenção; retomada restrita a recibos MY, sem checkpoint geral de evidência/política.

## Antes e depois das seis abas

| Aba | Antes | Implementação |
| --- | --- | --- |
| Visão Geral | Barra repetida e cards sem posição fixa do último resultado | Única barra global; Gate separado do modo; modal antes/depois; saúde e operação separadas; números de ativos/fila e rodapé alinhado |
| Orquestração | Propostas por MMV, fila e runs sobrepostos | Consulta paginada de jobs correlacionados aos runs, filtros de agente/marca/estado/período/ordem, drawer de IDs/diagnóstico, resumo por marca e problemas operacionais separados de esperas |
| Catálogo | Textos de atendido/pendente e ordenação por etapas feitas | Indicadores checkbox desabilitados com tooltip, prioridade inicial das lacunas, busca e drawer preservados; cobertura sem denominador permanece indisponível |
| Orçamento | Comando global duplicado e limites administrativos superiores ao Soft Launch | Sem barra global; limites validados em UI, aplicação, RPC e startup; confirmação com comparação; ledger continua distinguindo estimativa, reserva, custo atribuído e UNKNOWN |
| Políticas | Oito configurações extensas, sem escopo por marca | Matriz compacta dos agentes, marcas descobertas/canônicas pesquisáveis, switch/perfil e oito switches por marca, governança recolhida |
| Exceções | Qualquer falha ou delegação BLOCKED | UNKNOWN, falhas declaradas irrecuperáveis e delegações esgotadas; falhas recuperáveis ficam nas execuções; sem ações de recuperação inexistentes |

O antes/depois acima descreve o código e os contratos. **Não substitui validação visual autenticada.** A ferramenta de navegador falhou no foco/estado da janela e a revisão automática bloqueou ações. O operador autorizou inspeção exclusiva do QA; posteriormente o Computer Use foi interrompido pela tecla física Escape. Nenhuma captura autenticada válida foi produzida nesta entrega. Não usar a captura de VS Code como evidência do produto.

## Estado único de política e precedência

As configurações de marca ficam em `qa_execution_policy_revisions.profiles.brandControls[MARCA]`, com `enabled`, `mode` e `agents`. Marca descoberta ou canônica sem configuração entra desabilitada. Não há seed de ativação. A união de marcas inclui `catalog_mmvs`, `brand_connector_targets` e `brand_identities` ativas.

O switch Global AI Gate usa o latch financeiro existente `qa_budget_policy.enabled`; modo e pausa continuam na política versionada. O mesmo RPC grava a mudança e seu antes/depois na revisão auditada. Alterar modo não abre o latch implicitamente. Uma confirmação não cria permit, reserva ou autorização paga.

Precedência: pausa/modo global → marca → switch global do agente → marca × agente → evidências/dependências → admissão financeira. O backend revalida no materializador e no claim. Os lotes 28B explicitamente autorizados mantêm seus contratos e limites próprios; um lote fechado não é reaberto nem reutilizado.

- DISABLED: sem novos despachos.
- SHADOW: planejamento; sem materialização produtiva.
- SUPERVISED: execução dentro do escopo autorizado, sem aprovação individual por job.
- AUTONOMOUS: etapas elegíveis podem continuar no escopo configurado; isso não supre contratos financeiros ausentes.
- WATCH: perfil da marca nas políticas existentes; permite trabalho determinístico elegível e evidências/findings. Chamadas pagas permanecem impedidas nesse perfil. É diferente de SHADOW.

Não há justificativa obrigatória na UX. O servidor gera a descrição de operação e usa a identidade autenticada; revisão esperada e confirmação continuam obrigatórias. O RPC verifica Admin/Master ativo e usa o lock singleton existente. `anon` e `authenticated` não recebem EXECUTE nos novos RPCs; `service_role` não recebe UPDATE direto nas políticas financeiras.

Limites máximos preservados: US$ 10/mês, US$ 1/dia, US$ 0,50/agente/dia, um job global e um por marca. O startup apenas lê/valida estado; não altera política nem ativa execução ao reiniciar.

## Retomada e recuperação

O poll existente `claim_next_agent_job` consome checkpoints dos parents FIPE/MY concluídos. O fingerprint inclui decisões reais, identidade/MY e evidências de cada dependência, modo/pausa e configuração aplicável. Somente mudança desse checkpoint chama o replanejamento existente. Uma falha guarda código e etapa `EVENT_REPLAN`, sem repetir a tentativa sobre o mesmo checkpoint.

Quando modo e marca permitem, o mesmo claim usa `qa_s28b_materialize_work` para um passe limitado de FIPE e MY determinístico. Não cria um segundo dispatcher. Reutiliza os guards de evidência, revisão, idempotência e reserva. A seleção ignora trabalho já tentado sobre a mesma evidência e não retoma inferência paga incerta.

Spec e Price mantêm evidências próprias. A generalização remove a exceção hardcoded dos produtos 1240/1241 para `UNMATCHED_SPEC`: um mapeamento pendente não bloqueia a extração independente. A fonte precisa continuar VERIFIED e aplicável; fontes ambíguas não substituem outras fontes válidas. Classificações e resultados rasterizados existentes não são repetidos.

Backpressure: vinte pendências relevantes da marca limitam somente propostas marcadas como novo ciclo de descoberta; jobs já materializados e dependências independentes continuam. O planner e o materializador reavaliam o backlog, sem latch adicional. A redução do backlog permite novo ciclo. A contagem usa findings sem decisão mesmo antes da materialização de um caso, além dos casos de fonte pendentes.

Freshness continua sujeita aos contratos de evidência existentes, incluindo a janela de FIPE e monitoramento de fonte. Não há cron novo ou chamada de atualização paga nesta entrega. Evidência inalterada não recebe nova chave apenas porque mudou a revisão administrativa global.

## Evidência operacional e limites da prova

Antes da migração: revisão 98, DISABLED, pausado, admissão OFF, zero jobs QUEUED/RUNNING, 36 decisões humanas. Hash do conjunto de reservas: `5ab2ac3e6b8337ebaac61dbe006121b5`.

O claim real foi exercitado como `service_role` com rollback. A suíte QA também validou os RPCs de marca/global, Watch determinístico versus pago, bloqueio de marca independente, pausa e SHADOW, invariância de reservas e elegibilidade Spec de ambos os Compass apesar dos NEW_PRICE pendentes. Nenhuma decisão humana foi simulada no banco, nenhum job foi executado por essa prova, nenhum modelo foi chamado.

Os dois NEW_PRICE Jeep continuam sem decisão. Spec preserva os resultados existentes dos produtos 1240/1241 e não reextrai os PDFs. As três reservas Price UNKNOWN e o EX incerto são preservados. Não se atribui custo zero às tentativas anteriores.

A fixture Volkswagen contém oito URLs **sintéticas**, sete modelos e decisões simuladas em memória. Ela usa o planner e o dispatcher existentes para demonstrar planejamento incremental, deduplicação, retomada, limite de lote e backpressure. Não é descoberta real nem comprovação de sete MMVs enriquecidos em produção ou QA.

Watcher AI, NG e caminhos pagos Brand/MMV continuam dependentes dos respectivos transportes e contratos financeiros. Os oito switches são configuráveis, mas um switch não torna um transporte inelegível em executável. O piloto real permanece desativado para seleção pelo PO.

## Verificações

- 45 testes Web: 30 focados em Flight Control e 15 de regressão da reconciliação homologada de Price/Spec. Modais, identidade autenticada, confirmação, permissões, revisão concorrente, limites, oito switches, marcas e filtros/paginação.
- 9 testes dos adapters de contexto canônico e revisão de aplicabilidade Spec.
- 14 testes Volkswagen simulados: sete escopos, oito fontes, oito agentes, dispatch limitado, SHADOW, fingerprints, replay concluído, evidência nova, revisão/retomada, rejeição, pausa, marca nova, matriz, backpressure e limites.
- 4 testes do startup: identidade QA/SHA/flags, estado persistido, tetos e falhas de leitura.
- PostgreSQL 17 descartável, sem rede: política, actor, revisão, precedência, matriz, bounds e ACL; duas sessões reais produziram exatamente um commit e uma rejeição stale. A fixture copia somente o esquema necessário, sem dados operacionais/pessoais. Dependências 28B externas à fixture não são uma prova de execução integral local.
- SQL real QA com rollback: `scripts/agents/test/s28c-qa-rollback.sql`.
- `pnpm typecheck` dos nove pacotes e `pnpm build` finais passaram. O lint dos arquivos alterados passou. Typecheck e build foram executados sequencialmente para evitar disputa pelos tipos gerados em `.next`.
- `pnpm lint`: bloqueado por erro já existente em `packages/core/test/mmv-generation-integration.test.ts` (`consistent-type-imports`).
- `pnpm test`: core com 7 falhas/1115 sucessos; a base também apresenta falhas nos mesmos componentes (8 falhas/1114 sucessos na execução completa de comparação). A suíte raiz interrompe os pacotes dependentes ao falhar o core; a regressão focada é executada separadamente.
- `pnpm format:check`: dívida global de formatação em 248 arquivos; os arquivos alterados passaram na verificação própria.

## Deploy e homologação

Somente projeto Railway QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387` e Supabase `shfsjyjxmgwnlexmdkcs`. Produção e Legacy permanecem fora das alterações. O ambiente Railway tem nome interno `production` dentro do projeto QA; não confundir com o projeto de Produção.

Migrações efetivas: `20261213132852_qa_s28c_brand_operational_policy.sql`, `20261213133301_qa_s28c_brand_backlog_projection.sql` e `20261213134428_qa_s28c_replan_diagnostics.sql`. Elas não inserem uma revisão operacional ou abrem o Gate. A última preserva falhas resolvidas em histórico e separa o incidente ativo na projeção do Flight Control.

Deployment Web efetivo: **`b857e47e-31d7-4215-bd37-e63075f62277` SUCCESS**, código fixado em **`a52556cea78f502e3cc773a594a0fd5a7b8f29d0`**, concluído em 13/12/2026 às 10:53 BRT. Os 72 testes também passaram no build remoto. Startup: `QA_FLIGHT_START revision=98 mode=DISABLED paused=true`; `/api/health` respondeu `status: ok`. URL: <https://compra-carqa.up.railway.app/admin/agents/flight-control>. O Worker permanece no deployment/SHA homologado citado na auditoria, consumindo os RPCs atualizados. Commits posteriores somente de documentação não alteram o código fixado no deployment.

Snapshot pós-migrações: revisão 98, DISABLED, pausa, Gate OFF, zero marcas habilitadas e zero jobs abertos; hash de reservas idêntico ao anterior. As três reservas Price somam US$ 0,009131, todas UNKNOWN e sem custo atribuído. Os produtos 1240/1241 conservam 42/43 Specs. Foram executados zero jobs de agentes nesta entrega; as 36 decisões humanas e a cobertura canônica foram preservadas. O probe real dos adapters confirmou 29 marcas, filtros de execução e zero incidentes ativos de replanejamento, sem writes ou chamadas de provedor.

A comparação foi repetida depois do deploy, com o mesmo resultado. `git diff --check` passou; não há alterações em Legacy. Os advisors críticos do Supabase retornaram cobertura completa e nenhum issue crítico. **GO técnico para inspeção da UX em QA; homologação visual e ativação do piloto pelo PO continuam PENDENTE.** Não afirmar homologação integral das seis abas nem autonomia operacional real a partir desta publicação.

Homologação curta pela UX, sem inferência paga nesta entrega:

1. Conferir Visão Geral: Gate OFF, pausa, oito cards e barra global somente nessa aba. Abrir e cancelar o modal antes/depois.
2. Em Políticas, buscar uma marca e conferir os oito controles e defaults desabilitados. O PO escolhe depois uma ou duas marcas e o escopo do piloto.
3. Conferir Orquestração: filtros, paginação, drawer e separação de waits/incidentes; acompanhar retomada apenas no modo autorizado pelo operador.
4. Conferir Catálogo e ledger: checkboxes não editáveis, cobertura sem denominador, reservas UNKNOWN e preços pendentes preservados. Registrar as capturas autenticadas que faltam.
