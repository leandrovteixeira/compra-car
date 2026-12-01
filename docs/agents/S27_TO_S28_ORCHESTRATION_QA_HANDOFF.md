# S27 → S28 | Orquestração supervisionada em QA

Estado conferido em 2026-12-01 (Supabase staging e Railway QA).

## Regra fundamental
Orquestração significa **propostas de execução** até a autorização transacional. Um agente não concede a outro permissão para criar identidade canônica, publicar preço ou aplicar spec. Cada transição revalida o banco, escopo, fonte, orçamento e estado de revisão. Todo job usa chave idempotente estável e apenas um responsável por MMV/produto/etapa.

## Grafo de dependências
Watcher → fontes validadas → Brand Connector → MMV Discovery → FIPE-first → Model Year (somente fallback quando FIPE não resolve) → [Price Intelligence, Spec Intelligence].

Price e Spec podem ser paralelos **após** identidade MMV + MY canônicos. O Spec Agent exige prova de fonte por produto/versão/MY, Source Quality Gate e aprovação da canonicalização. Nenhum agente escreve diretamente em `product_specs` sem decisão atômica autorizada.

## Escopo dos jobs
- Watcher: coleta incremental, sinais, nenhuma criação canônica.
- Brand Connector: fontes oficiais homologadas; mudança de fonte passa por revisão.
- MMV: candidatos para revisão, sem criar MMV sem decisão.
- FIPE: consulta direcionada ao MMV canônico; sua evidência prevalece sobre pesquisa direcionada MY.
- MY: somente MMV sem MY canônico, e somente se FIPE comprovadamente não resolveu. Não usar PY como atalho.
- Price: pesquisa e proposta versionadas, sem gravar preços não aprovados.
- Spec: PDF/HTML com hashes e origem, qualificação por linha, mapeamento canônico, gravar valores na mesma transação de APPROVE/CREATE/MERGE. Casos com geometria incerta devem ficar bloqueados.

## Admissão orçamentária
- Uma reserva `UNKNOWN` bloqueia novos jobs pagos naquele orçamento até conciliação por telemetria do provedor.
- `reserved_usd` é compromisso orçamentário, não sinônimo de tokens consumidos.
- Conferir `agent_ai_usage_events`, `agent_spend_reservations` e `agent_spend_budgets`; jamais liberar valores apenas porque o job terminou.
- Disparo e orçamento devem ser confirmados na **mesma fronteira transacional** da fila, para impedir corrida entre workers.
- Dry-run sem acesso a chave OpenAI, sem mutação, deve produzir `ELIGIBLE`, `WAITING_REVIEW` ou `BLOCKED` por etapa, com reason code.

## Situação do piloto Ranger XLS MY2027
- Produto 1236; 107 propostas de evidência, 42 fontes corroboradas após Quality Gate, 54 apenas PDF, 11 ambíguas.
- 42 casos de spec em WAITING e nenhum valor aprovado/aplicado em 2026-12-01.
- QA web: branch `qa/s27d-spec-value-review-20261106`; agent-worker: `integration/s27-supervised-ford-pipeline`; Watcher ainda em `sprint-24-watcher-local`. **Não substituir uma branch pela outra sem reconciliação de mudanças**.
- Reservas Ford Brand Connector e MMV Discovery: US$ 2 cada, status `UNKNOWN` desde 2026-11-05. Não zerar ou renovar sem evidência. Reserva Spec Ford conciliada US$ 0,110769.

## Critérios de aceite antes da semi-autonomia
1. Dois casos reais de QA aprovados no drawer: um binário (ex.: Bluetooth) e um numérico (ex.: tela 10\"), com validação de `product_specs`, observação, seleção, alias, decisão e histórico.
2. Rejeitar, Adiar, conflito de alias, unidade divergente e repetição idempotente não aplicam valores incorretos.
3. Reconciliação dos dois budgets `UNKNOWN` ou bloqueio comprovado com telemetria.
4. CI + regressão cruzada das branches e workers, sem alterar Produção.
5. Dispatcher de QA rodando primeiro em dry-run auditável, depois supervisão por marca e orçamento, sem execução irrestrita.
6. Observabilidade por job: parent_run_id, origem, estado, custo reservado/real, motivo de bloqueio e destino da revisão.

Implementado no Core: `s27-orchestration-preflight.ts`. **Ainda não conectado a um dispatcher de jobs**. S28 deve integrar esta política ao dispatcher transacional e ao Flight Control.
