# Recuperação do Scheduler Watcher — QA

Logs reais confirmaram `WATCHER_SCHEDULER_ENQUEUE_ENABLED=true`, com `POLICY_OR_WINDOW_NOT_ADMITTED`. O cron executava; a admissão legada exigia uma janela WATCHER inexistente e a política 696 mantém WATCHER=false. O novo contrato RECOVERY_V1 utiliza `qa_watcher_schedule_tick`, com controle atual do agente e pausa, quatro janelas por tick, chave única fonte/janela e recibo operacional. Compatibilidade legada é preservada quando a variável de contrato não é informada.

O cron passa a verificar a retomada a cada cinco minutos. Isso não muda as duas janelas da fonte (11/23UTC), nem a frequência dos outros agentes do Flight Control. A coleta não chama AI; ativação de AI não é autorizada por este contrato. O serviço permanece QA-only e valida a URL do projeto antes de acessar o banco.

Enquanto o usuário decide entre preservar 696 integralmente e autorizar uma revisão restrita do switch WATCHER, o resultado real deve ser BLOCKED_AGENT_DISABLED, com inserted=0 e aiCalls=0. Não contornar esse bloqueio. Há 33 janelas faltantes no intervalo verificado de 31 dias, incluindo uma lacuna anterior ao último job de 14/12. RSS atual não comprova a cobertura histórica completa; o recibo registra CURRENT_FEED_ONLY. Não fabricar notícias nem análises.

Regressões dirigidas: 19 testes e typecheck dos agentes passaram. Os cinco comandos globais foram executados: typecheck e build passaram; lint/test/format têm pendências preexistentes documentadas nos logs locais `.local-reports/recovery-*`. SQL real em QA, recuperação histórica, fachada manual e rollback estão na branch `fix/qa-watcher-chain-recovery`; Web em `fix/qa-watcher-input-web`.

Rollback: commit 6e013db44b512987d8befcd81d232ea1a3832823, start `pnpm --filter @compra-car/agents exec tsx watcher-scheduler-cli.ts`, cron `0 11,23 * * *`. Nenhuma variável secreta é alterada. Production, Legacy, finanças e política 696 preservados.

Deploy QA confirmado: 54471b2cfa40ef15d537f0d94cc99acc9bdb9454, deployment c79bf095-ac4b-49ac-b706-0a58c9f7da30 SUCCESS. Execução natural às 17:50:35UTC: BLOCKED_AGENT_DISABLED, enqueueEnabled=true, inserted=0, aiCalls=0, política696. Sem considerar o serviço como saudável apenas por cron vivo. Recibo completo na branch Web: docs/agents/watcher-incremental-qa-receipt.json.
