# Planner V2 M4.1 — pacote do Worker QA

Base: Worker efetivo `7644df116adf1f8c0b3d1f097964de872b977943`.

Pesquisa determinística `ENTITY_SOURCE_RESEARCH_V1` no Worker e Source Monitor existentes, por MM/MMV sem produto/MY, oportunidade Watcher e pesquisa de identidade de produto existente. Limite de três fontes aprovadas por execução; zero chamadas de IA. Observação de fonte não satisfaz cobertura e não autoriza aplicação. Não existe produtor ou dispatcher V2 neste pacote.

O cliente QA e o último gate OpenAI transportam o contrato `PLANNER_AUTHORITY_V1`. Chamadores antigos pertencem exclusivamente à V1/epoch 1. As migrations QA protegem gravações operacionais e exposição financeira, preservando settlement e UNKNOWN. V1 continua ativa; nenhuma configuração da política 701 é alterada.

Validação local do pacote: typecheck de core, adapter-supabase, adapter-openai e agents; oito testes core, 13 do transporte com mocks e dois do handler. Vinte e dois cenários Postgres M4.1 e 15 de ledger/rehearsal isolados, com regressões reais de contexto/checkpoint e fencing em QA sob rollback. Novas capabilities rejeitam flags de permits legados; checkpoint financeiro conserva as validações originais e admite somente recibo imutável, sem conceder claim/reserva/send. O recibo de pesquisa é metadado apenas do novo provider, preservando identidade e limites congelados.

BOOTSY_PLANNER_AUTHORITY e BOOTSY_PLANNER_EPOCH são configuração explícita de implantação, fixada no boot. Ausência de ambos significa V1/1; valores parciais/inválidos são recusados. Nenhum cliente consulta/adota o epoch atual automaticamente. As variáveis não foram alteradas em QA e a constraint M4.1 continua proibindo V2. Publicação e heartbeat devem ser conferidos no relatório completo.

Rollback do Worker: retornar ao SHA base conservando a autoridade V1/epoch 1 e os fences do banco. Não apagar auditoria, reduzir epoch, repetir sends nem liberar UNKNOWN. Transição DRAINING/V2 exige M4.2 aprovada e outra migration; a constraint atual só admite V1.
