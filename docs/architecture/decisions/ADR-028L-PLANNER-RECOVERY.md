# ADR 28L Hotfix — Planner timeout e recuperação do Worker

Data: 24/12/2026. Escopo exclusivo QA. Decisão implementada.

O poll executava o fingerprint no WHERE de todos os jobs históricos elegíveis e
novamente na projeção, antes do LIMIT 10. O cancelamento 57014 abortava a
transação inteira, inclusive tick/checkpoints e reivindicação. A 28L adicionou
monitoramento confirmado e comparação com produtos históricos sem índices
equivalentes à normalização de identidade. EXPLAIN comprovou a varredura dos
346 produtos sem vínculo para um único MMV. Há também timeouts anteriores à
publicação 28L no preflight pago; não se atribui todo o início do incidente à 28L.

A solução usa metadata já existente do job: revisão barata dos dados de entrada,
last check, retry e último checkpoint bem-sucedido. Seleção ordenada e LIMIT 1
ocorrem antes do fingerprint. O hash semântico continua decidindo se reassess é
necessário. Metadata de replan não invalida sua própria revisão de entrada.
Política, revisões humanas, dados canônicos, fonte confirmada, conclusões de
jobs/runs, preços, observações, histórico FIPE e mudança de hora invalidam o cache.

Query canceled e outros erros do item são capturados dentro da subtransação do
item, conservando o último checkpoint e registrando SQLSTATE/etapa. Retry em um
minuto e ordenação por última avaliação deixam outros itens progredirem.
O checkpoint global é verificado antes de repetir MY/dependências; variáveis de
checkpoint global e fingerprint por item não ficam confundidas.

A proposta FIPE tem CTE MATERIALIZED, calculada uma vez, e guarda CASE impede
monitoramento confirmado fora de seu ramo. Índices de expressão em products sem
mmv_id e catalog_mmvs usam exatamente marca/alias, modelo e versão normalizados.
Nenhum filtro de equivalência, status ou forward-only é relaxado; 42 MMVs tiveram
os mesmos máximos/recibos antes/depois, e 42 propostas mantiveram resultado idêntico.

O tick coalesce janelas atrasadas na última janela já vencida. last_at conserva
a janela, next_at é a próxima, scanned_at é o momento de recuperação. A janela
operacional de uma hora usa scanned_at, preservando políticas e sem replay de
todas as janelas perdidas. A deduplicação existente controla o trabalho por alvo
e evidência; autoRun, guardas, locks, concorrência e orçamento continuam vigentes.

Erros do RPC mantêm SQLSTATE e etapa em campos sanitizados; o Worker não registra
mensagem livre, SQL ou credenciais do erro. Poll lento ou com claim registra
duração e quantidade. Não há nova tabela, fila, página ou controle de operação.

Trade-off: a revisão barata é global e pode invalidar itens independentes após
uma mudança legítima; o trabalho é distribuído em polls, mantendo o fingerprint
semântico como segundo filtro. Leitores devem respeitar os timestamps de
atualização existentes. Alterações de catálogo fora desses contratos não são
autorizadas por esse cache. A verificação horária limita envelhecimento de
dependências temporais. Não se aumenta statement_timeout global.

Provas, métricas, deployments e pendências:
[relatório](../../agents/S28L_HOTFIX_RESULTS.md).
