# ADR 28G — Watcher Scheduler: ausência de admissão é no-op

Data: 2026-12-20. Status: implementado; validação e publicação registradas no relatório 28G.

## Contexto

O Scheduler QA usa `watcher_enqueue_schedule_job`, com retorno tabular de no máximo
um recibo `{job_id, inserted}`. A função pode retornar zero linhas por política,
janela ausente ou janela não admitida. O CLI confundia essa resposta com corrupção
de contrato e encerrava o cron com `WATCHER_SCHEDULER_RECEIPT_INVALID`.

Na auditoria, WATCHER estava OFF e não havia linhas WATCHER em `qa_s28e_windows`.
Os logs de 20/12 às 11:06 UTC confirmam o erro. Não há evidência de falha de
persistência nem necessidade de outro scheduler.

## Decisão

- `[]`: saída normal `SKIPPED/POLICY_OR_WINDOW_NOT_ADMITTED`.
- Uma linha válida: `PASS`, preservando `jobId` e `inserted` do banco.
- Nulo, formato não tabular, múltiplas linhas, UUID inválido ou boolean inválido:
  falha `WATCHER_SCHEDULER_RECEIPT_INVALID`.
- Erro do RPC: falha `WATCHER_SCHEDULER_ENQUEUE_FAILED`, sem expor diagnóstico bruto.
- Fora das janelas UTC já existentes: `SKIPPED/OUTSIDE_WINDOW`, sem RPC.

As janelas 11/23 UTC, chave de idempotência `(source_id, window_utc)`, origem RSS,
controles globais, locks, Worker e admissão financeira permanecem no caminho
existente. O Scheduler não habilita WATCHER, não chama OpenAI e não cria um fluxo
alternativo. A recusa não recebe um motivo mais específico do que o contrato SQL
permite afirmar.

## Limites

Esta decisão não resolve a classificação semântica nem o handoff genérico dos
eventos SOURCE_MONITOR. Hash diferente confirma diferença de representação,
sem provar novidade automotiva. O relatório 28G distingue fatos, hipóteses e
pendências; não habilita inferência paga para Brand ou FIPE.
