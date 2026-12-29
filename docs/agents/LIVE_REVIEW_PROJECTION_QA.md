# Estado reconciliado na projeção — QA

Migration aplicada: 20261229234449_qa_live_review_projection.
A visão qa_review_investigations agora usa qa_review_actionability ao vivo, após materializar os IDs elegíveis, para FINDING, CASE e FIPE. O diário permanece inalterado, com histórico e recibos. Nenhuma função de prova, integridade, orçamento, admissão ou publicação mudou: hashes comparados e iguais.

Auditoria completa por entidade em reconciled-review-projection-audit.json: 55 entidades históricas elegíveis, uma revisão MMV ativa, 46 investigações, três findings delegados a candidatos FIPE e cinco decisões preservadas. Cinco marcas cobertas; BAIC sem pendências. H6 e Ora 5 continuam decididos. Nenhum job pago foi disparado manualmente.

Teste SQL live_review_projection.sql altera somente o contrato do diário dentro de transação, simula readiness defasado e verifica que todos os motivos vêm do contrato atual, com rollback completo. Sem resíduos de teste. RLS/security_invoker e grants mantidos. Rollback qa_live_review_projection.sql tem guarda de hash contra alterações paralelas. Worker binário continua 6df2dec, sem necessidade de novo deploy. Web correspondente: branch fix/qa-reconciled-review-projection; relatório completo RECONCILED_REVIEW_PROJECTION_QA.md.

Política696, orçamento, concorrência, UNKNOWN, catálogo e histórico são preservados. Production e Legacy intocados. PENDENTE: inspeção visual interativa por indisponibilidade do helper; componentes cobertos por renderização e regressões Web.

Web 0c99c3b9 publicado com sucesso no deployment QA 7a5a3179-9893-4be6-8de1-3320bc509c8b, healthcheck OK. Cadeia completa de guards preservada e aprovada. Presenter real sobre 55 entidades QA: zero divergências. Integridade: hashes iguais antes/depois. Visão ao vivo: 352,719 ms, sem timeout. Rollback da visão ensaiado em transação e desfeito; nenhum dado modificado. Checkpoint 23:55Z confirma catálogo, preços publicados, FIPE, arquivo e política 696 iguais ao início 23:40Z, UNKNOWN16 e zero reservas/despesa nova. Recibo final na branch Web: docs/agents/reconciled-review-projection-qa-receipt.json.
