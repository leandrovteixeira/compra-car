# Planner V2 M4.1 — pacote do Worker QA

Base: Worker efetivo `7644df116adf1f8c0b3d1f097964de872b977943`.

Pesquisa determinística `ENTITY_SOURCE_RESEARCH_V1` no Worker e Source Monitor existentes, por MM/MMV sem produto/MY, oportunidade Watcher e pesquisa de identidade de produto existente. Limite de três fontes aprovadas por execução; zero chamadas de IA. Observação de fonte não satisfaz cobertura e não autoriza aplicação. Não existe produtor ou dispatcher V2 neste pacote.

O cliente QA e o último gate OpenAI transportam o contrato `PLANNER_AUTHORITY_V1`. Chamadores antigos pertencem exclusivamente à V1/epoch 1. As migrations QA protegem gravações operacionais e exposição financeira, preservando settlement e UNKNOWN. V1 continua ativa; nenhuma configuração da política 701 é alterada.

Validação local do pacote: typecheck de core, adapter-supabase, adapter-openai e agents; sete testes core, 12 do transporte com mocks e dois do handler. Migrations previamente testadas em Postgres 17 isolado sem rede. Publicação QA e heartbeat devem ser conferidos no relatório M4.1 completo antes do aceite.

Rollback do Worker: retornar ao SHA base conservando a autoridade V1/epoch 1 e os fences do banco. Não apagar auditoria, reduzir epoch, repetir sends nem liberar UNKNOWN. Transição DRAINING/V2 exige M4.2 aprovada e outra migration; a constraint atual só admite V1.
