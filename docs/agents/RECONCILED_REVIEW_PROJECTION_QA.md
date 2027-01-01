# Projeção reconciliada de revisões — QA

A fila e o detalhe usavam o gate atual somente para admissão. Motivo, recomendação e avaliação ainda podiam vir do payload imutável da descoberta. A apresentação agora deriva exclusivamente de `ACTIONABLE_REVIEW_V1`, consultado novamente em cada leitura, para todos os agentes. O finding original continua como registro de auditoria; ele não é a autoridade de estado operacional.

`reconciledReviewPresentation` é o contrato comum de apresentação. Lista, endpoint de detalhe e página da descoberta usam esse contrato. O detalhe não apresenta controles se a reconciliação atual passou a investigação ou decisão. A decisão transacional continua revalidando evidência, integridade e concorrência no servidor.

Preço usa identidade, valor, fonte e período do contexto de prova atual. O resumo responsivo contém identidade/MY, valor, vigência, fonte e ação. Data de observação não é apresentada como vigência comprovada. Condições comerciais e bônus permanecem completos em `details` fechado por padrão. Opções humanas necessárias de MMV/MY/Spec/FIPE permanecem nos controles existentes.

No banco QA, a migration `20261229234449_qa_live_review_projection` faz a visão de investigações consultar o gate atual depois de materializar os IDs elegíveis. O diário de readiness é histórico e nunca substitui a evidência atual. Nenhuma função de integridade, admissão, orçamento, publicação ou decisão foi alterada.

## Auditoria completa

Foram auditadas 55 entidades ainda elegíveis na política histórica: uma revisão MMV ativa, 46 investigações e oito findings FIPE delegados aos candidatos próprios. Uma razão do diário divergia do gate atual. BAIC não possui pendências; GWM, Jeep, Kia e Volkswagen foram incluídas. H6 e Ora 5 já decididos permanecem no histórico. Recibo por entidade está na branch SQL `fix/qa-reconciled-review-state`, arquivo `docs/agents/reconciled-review-projection-audit.json`.

## Verificação e limites

Regressões cobrem contrato comum em cinco agentes, alteração de fonte/estado, decisão concluída, ausência de contrato sem fallback obsoleto, lista e detalhe, UX compacta e condições recolhidas. SQL simula diário defasado e verifica a visão ao vivo, com rollback integral. Os hashes das funções de integridade foram comparados antes/depois e são iguais.

Typecheck passou (9/9). Build do monorepo passou. Os testes focados passaram. `pnpm lint`, `pnpm test` e `pnpm format:check` foram executados e registram backlog fora do escopo: 55 avisos preexistentes de lint; seis falhas de asserção preexistentes e três timeouts no teste global de core; 220 arquivos fora do padrão na primeira verificação global. O arquivo com timeouts passou isoladamente (18 testes). Os arquivos alterados passam no formatador e no lint dirigido. Logs locais em `.local-reports/projection-*` não são versionados.

PENDENTE: inspeção visual interativa, pois o helper de automação de desktop desta sessão não inicia. Os componentes foram renderizados em testes e o deploy deve preservar todos os guards anteriores. Nenhuma publicação ou aprovação é feita pela migração; nenhum job pago é disparado manualmente.

## Rollback

Publicado em QA: Web `0c99c3b964dbcb3d3bfa17c18e9db437a8e6b6a0`, deployment `7a5a3179-9893-4be6-8de1-3320bc509c8b` SUCCESS e healthcheck OK. Os 23 passos da cadeia de build passaram localmente e no deploy. Presenter real aplicado às 55 entidades QA: zero divergências de estado/motivo. Visão de investigações: 352,719 ms em EXPLAIN ANALYZE; rollback da visão ensaiado em transação e desfeito. Recibo: `reconciled-review-projection-qa-receipt.json`. Catálogo, publicações, FIPE, arquivo, política 696 e UNKNOWN16 iguais ao checkpoint inicial desta correção.

Reimplantar Web `f249ad807acac8c45d42e0defb4a16674fb5dac9`, restaurando o SHA do startup guard. Se necessário, aplicar `supabase/rollback/qa_live_review_projection.sql` da branch SQL; ele bloqueia rollback se a visão foi alterada em paralelo. Worker permanece `6df2dec86e3d913b5c7b0de2a77f38b210f64b54`. Catálogo, decisões, diário, finanças, política 696 e Legacy são preservados.
