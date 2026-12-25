# Flight Control — contrato global de ativação
25/12/2026. QA. Decisão de produto implementada.

A elegibilidade operacional depende de modo/pausa globais, switch global do
agente, ON/OFF da marca, janela, evidência/dependências e admissão financeira.
brandControls[marca].agents e o perfil local histórico não são autorização.
Gate IA regula inferência paga; não substitui autorização determinística.

O helper existente qa_s28_brand_policy_reason centraliza agente/marca. O
diagnóstico de bloqueios foi alinhado. RPCs antigos mantêm assinaturas para
clientes durante publicação, mas ignoram p_agents/p_mode e gravam apenas enabled.
A migração cria revisão nova, preserva a anterior e remove agents/mode das
marcas atuais. Não muda globals, Gate, frequência, orçamento, fonte, revisões,
identidade, contratos técnicos, locks ou deduplicação.

Auditoria: dois leitores operacionais SQL (helper e diagnóstico), dois escritores
(edit/toggle), projeção TS agent-work-plan, lista simples, componente antigo de
marcas e contagem por agente. Labels BRAND_AGENT_DISABLED permanecem somente para
interpretar recibos históricos. Migrações anteriores e suas fixtures históricas
não são reescritas como se o contrato novo sempre tivesse existido.

Web parte de 001fb9cb, banco parte de 196bda30. As árvores publicadas diferem;
usar uma única árvore para ambos causaria regressões fora do escopo. Worker
continua 7328d807; o banco atualiza sua elegibilidade sem redeploy do Worker.
Nenhum controle ou dependência novo. Ver FLIGHT_ACTIVATION_RESULTS.md.
