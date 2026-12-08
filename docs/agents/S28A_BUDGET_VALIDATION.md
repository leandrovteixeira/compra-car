# Validação 28A

- PostgreSQL QA em transação revertida: fallback com política desabilitada,
  reserva vinculada, fechamento UNKNOWN, rejeição de nova admissão do mesmo
  job e bloqueio pela exposição histórica. A migração completa também foi
  carregada em transação revertida para validar a definição da view.
- Node 22: 14 testes focais de orçamento e coletor, incluindo paginação
  inválida, 429, timeout simulado e recuperação. Typecheck do monorepo
  e build web passaram. O build exigiu subprocessos fora do sandbox.
- A suíte padrão no sandbox não iniciou os subprocessos do Vitest.
  Lint e formatação globais reportaram pendências fora da entrega.
- Concorrência do novo RPC, cenários isolados de virada UTC, limites mensal
  e diário, coleta ao vivo e rotação ponta a ponta ficam pendentes.

Nenhuma migração permanente, configuração Railway, coleta OpenAI, chamada
paga, mudança de teto, baixa de UNKNOWN ou processamento de fila foi realizado.
