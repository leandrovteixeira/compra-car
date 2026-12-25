# Flight Control — contrato de ativação simplificado
25/12/2026. QA exclusivamente. Production e Legacy preservados.

## Resultado e auditoria

Revisão 695 → 696 pela migração 20261225152942_qa_global_agent_brand_activation.
BAIC, GWM, Jeep, Kia e Volkswagen ON; Ford OFF. Agentes globais iguais:
Brand/MMV/FIPE/MY/Spec/Price ON, Watcher/Generation Classifier OFF.
Se futuramente ligados globalmente, esses especialistas continuam sujeitos
às condições técnicas e financeiras próprias, sem permissões locais adicionais.

As seis frequências continuam 4x/dia, autoRun e hora inicial preservados.
Próxima janela das cinco marcas: 25/12 às 18h BRT (21h UTC).
Gate, modo/pausa globais, tetos, slots, todas as reservas e revisões humanas
comparados antes/depois sem alteração. Zero reservas/custos novos e zero
jobs novos/duplicados na janela auditada. Não foi gerado trabalho artificial.

[Recibo](FLIGHT_ACTIVATION_RECEIPT.json) e
[ADR](../architecture/decisions/ADR-FLIGHT-ACTIVATION-CONTRACT.md).

Leitores SQL operacionais: qa_s28_brand_policy_reason e qa_s28_flight_job_blocks.
Escritores: qa_s28_edit_brand_control e qa_s28_toggle_flight_control. Todos
alinhados. Auditoria de pg_proc após migração: zero leitores de matriz legada.
Assinaturas RPC mantidas para publicação gradual, mas p_agents/p_mode ignorados.
A política anterior conserva o histórico; a atual grava somente enabled na marca.

Leitores Web/TS auditados: FlightSimplePolicies, FlightBrandControls,
FlightControlV2 e agent-work-plan. Linhas de marca agora mostram nome, ON/OFF e
eventual estado global real; não listam agentes ou perfil local. Editor antigo
também perdeu a matriz, evitando sua reintrodução. Contagem por agente utiliza
switch global e marcas ON. Parser/adapter não encaminham autorização local.
Labels BRAND_AGENT_DISABLED permanecem somente para recibos históricos.
Migrações já aplicadas não foram reescritas; fixture executável do predicado
e regressão de MY usam o novo contrato/global switch.

## Guardas preservadas

A remoção da matriz não autoriza inferência paga. Permanecem fonte/identidade,
revisão, dependências, janela, regras técnicas, deduplicação, concorrência e
Budget Control. Gate OFF recusa provider pago, mas permite Source Monitor e
FIPE determinísticos explicitamente autorizados. Não há novos controles,
páginas, filas, dependências nem aprovação sintética.

## Validação

35 testes Web PASS e 14 testes de Planner PASS. Cobrem renderização sem listas,
switches, persistência/segurança das ações, matriz ignorada, global pause,
dependências, orçamento, retry e idempotência.
Regressão SQL atual de QA PASS com rollback: cinco marcas e seis agentes,
legado false ignorado, marca OFF, agente OFF, especialistas globais, Gate pago
vs determinístico, RPC compatível idempotente, frequência e reservas intactas.
Fixtures/rollback não são execução real de agentes.

pnpm typecheck: 9 tarefas PASS. pnpm build: PASS.
Lint direcionado nos cinco módulos alterados: PASS.
pnpm lint global falha em core não alterado; pnpm test --concurrency=1 terminou
com 1113 PASS/9 FAIL no core (1122), interrompendo pacotes seguintes.
format:check aponta 258 arquivos existentes. Logs em %TEMP%/activation-*.log.
Não se declara suíte global verde. Node local 24.18 versus engine 22.

PENDENTE: inspeção visual autenticada do Flight Control em QA. O helper de
Computer Use falhou nas tentativas com "O sistema não pode encontrar o caminho
especificado (os error 3)". Não houve login automatizado, bypass de autenticação
ou alteração de switches para demonstrar a UX. Renderização foi comprovada pelos
testes de componentes; saúde remota é uma prova separada.

## Commits e publicação

Banco: branch fix/flight-activation-contract, commit 615397a5 (migração e prova).
Web: branch fix/flight-activation-web, commit 389037b5, baseada na Web publicada
001fb9cb. Migração baseada no Worker 196bda30; não se substituiu uma árvore pela outra.
Worker continua no deployment 44b916ba-ec8e-4784-9595-9db0ad9cf608 / 7328d807.
Web QA deployment 0d1352b7-3efc-42a4-8777-3f9f2a60ee36.
Deployment SUCCESS em 25/12 às 12:41:06 BRT. Verifier
600ba0a5-7b02-4c18-87c0-c9e17bfe2b1e VERIFIED:
GET https://compra-carqa.up.railway.app/api/health → 200 em 174 ms.
Isso comprova saúde remota; não substitui a inspeção visual autenticada pendente.

Supabase QA shfsjyjxmgwnlexmdkcs. Railway projeto Compra Car QA
ebeddc5e-bb68-4fce-96b3-a43bb9e4d387, ambiente 5a264f14-4d5b-465d-a327-32607dcb698e.
Seu nome interno production pertence ao projeto QA. Production não foi acessado.
