# Sprint 28B — publicação e segundo lote Price

Base do Worker QA reconciliada: d16721a71f121479b0bc5f08b09e849d168e3e93.
A branch fix/s28b-price-recovery contém a correção anterior, diagnóstico no
transporte compartilhado dos agentes pagos, preservação de metadados no job
e preservação do bundle redigido antes da persistência canônica.
O repositório existente suporta repetir a persistência do mesmo bundle/IDs
sem chamar OpenAI; não se autoriza replay de uma geração incerta.

A migração 20261212161948 estende somente o autorizador existente para aceitar
um lote unitário do SX 1233, mantendo suporte ao lote de dois itens e rejeitando
um lote unitário EX. Gate, budgets, claim exclusivo, hash congelado, contador,
admissão, fechamento e pausa permanecem os existentes. Limites: US$10/mês,
US$1/dia, US$0,50/dia/agente, 1 job global e por marca.

Flight Control é publicado separadamente sobre sua base efetiva 48402b81,
na branch fix/s28b-price-flight-control. A gaveta de exceções exibe somente
campos permitidos de diagnóstico; prompts, bodies e propriedades desconhecidas
não são renderizados. O controle de acesso administrativo existente permanece.

Validação anterior à publicação: 29 testes do adapter OpenAI, 22 dos scripts
do Worker e 28 testes Web passaram; dois testes de replay idempotente do core
passaram. Testes PostgreSQL dos lotes de dois e de um SX passaram com rollback,
incluindo rejeição de EX unitário, repetição, UNKNOWN e pausa após falha.
Nenhuma chamada de geração foi feita nesses testes.

EX original preservado: job 51b05c0b-4fa3-47d5-9940-563def84dc56,
reserva e385738b-8334-4856-b33e-4f1c94a206ce UNKNOWN US$0,003041,
sem resposta/request ID recuperado e sem novos agregados de uso/custo importados.
O modelo solicitado foi gpt-5.6-luna. ALLOWED no Gate não prova aceitação pelo
provedor. Não há OPENAI_ADMIN_KEY nas credenciais QA examinadas para obter
novos agregados; ausência desses dados não demonstra custo zero.

Pré-lote: política 38 DISABLED/paused, budget OFF, zero jobs ativos;
SX elegível com evidenceVersion 726f9a9cddd53b1125bf552b3a3f5e1f e sem job anterior.
Resultados efetivos de deployment e execução são registrados após o postflight.
