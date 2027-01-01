# Tabela única de revisões — QA

Restaura o layout anterior à apresentação compacta: Marca, Modelo, Versão, Descoberta, Valor, Agente, Data, Confiança, Status e Recomendação, incluindo cabeçalhos de ordenação, filtros existentes, paginação, apresentação mobile e componentes de decisão. Condições comerciais completas continuam recolhidas no detalhe de preço.

## Estados apenas de apresentação

- AGUARDANDO: o contrato reconciliado atual oferece uma decisão humana executável.
- INVESTIGANDO: ainda depende de evidência, identidade, MY ou processamento; não monta componentes de decisão nem faz fetch de detalhe para decisão.
- RESOLVIDO: decisão registrada/aplicada, exibida na mesma tabela como histórico somente leitura. Rejeições também encerram a revisão e continuam rastreáveis.

Os estados novos pertencem a `ReviewInboxStatus`, na aplicação Web. Não foram acrescentados ao domínio, às tabelas ou às decisões canônicas. Os filtros anteriores de aprovado/rejeitado continuam consultando a disposição histórica, exibida como RESOLVIDO. Adiado permanece disponível. A visualização padrão é Todos; Investigando e Resolvido têm filtros próprios.

A fila usa as mesmas fontes existentes: revisões elegíveis, visão ao vivo de investigações e recibos de decisões. Paginação das fontes é lida de forma limitada, sem escrita e sem gerar findings. Casos com múltiplas identidades comerciais mantêm suas linhas distintas; overlays de investigação/decisão não duplicam a entidade. Recibos repetidos da mesma entidade apresentam a decisão mais recente, preservando todo o histórico na origem. Não há painel separado de investigação; o link histórico de decisões abre o filtro Resolvido na mesma tabela.

O gate universal permanece obrigatório: quando o estado reconciliado deixa de permitir uma decisão, a linha passa a INVESTIGANDO e seus controles não são montados. Publicação e validação transacional não foram modificadas. Não houve migration, mudança de banco, Planner, Worker, agentes, política, orçamento ou concorrência. Production e Legacy intocados.

## Validação

Typecheck: 9/9. Build completo: passou. Testes dirigidos de tabela, filtros, integração da fila, paginação, dedupe, detalhe reconciliado, preço e atualização: 23 testes passaram. Lint dirigido dos arquivos alterados e formatador dirigido executados. A cadeia de guards anterior é preservada no deploy e recebe o teste da tabela.

Comandos globais executados: `pnpm lint`, `pnpm typecheck`, `pnpm test`, `pnpm format:check`, `pnpm build`. Backlog global fora do escopo: lint com 55 avisos preexistentes; core com 1148 testes aprovados e seis falhas preexistentes; formatador com 218 arquivos preexistentes fora do padrão. Logs locais em `.local-reports/table-*` não são versionados.

PENDENTE: inspeção visual interativa, pois o helper de desktop desta sessão permanece indisponível. A tabela e os filtros foram renderizados em testes.

## Rollback

Publicado em QA: Web `9e738980e21d152c94be376c769d5ff8e17e2118`, deployment `f48625c6-c54f-4bb9-b1e4-ae1a1114286e` SUCCESS, healthcheck OK. Cadeia de 24 comandos de guard/build aprovada. Fontes reais QA: um finding com decisão humana disponível, 46 investigações e 152 recibos históricos para 111 entidades de decisão. Recibos repetidos são consolidados somente na apresentação; registros originais permanecem intactos. Checkpoints de preservação de 01:14Z e 01:18Z confirmam os mesmos hashes de catálogo, publicações, FIPE, arquivo e política 696, com UNKNOWN16. Recibo e configuração anterior: `review-table-lifecycle-qa-receipt.json`.

Reimplantar Web `0c99c3b964dbcb3d3bfa17c18e9db437a8e6b6a0`, restaurando seu SHA no startup guard e a configuração de build anterior registrada no recibo deste ajuste. Não há rollback de banco. Worker permanece `6df2dec86e3d913b5c7b0de2a77f38b210f64b54`.
