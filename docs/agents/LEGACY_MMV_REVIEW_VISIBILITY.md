# Sprint 28 — visibilidade da reconciliação de produtos (QA)

Base Web: `fix/qa-review-archive-web`, e62080cc. Esta base difere da base
Worker; nenhum arquivo do Worker foi transplantado para a aplicação Web.

`LEGACY_PRODUCT_IDENTITY_GAP` representa uma obrigação do produto/MY
existente. A existência de uma versão com o mesmo nome não resolve essa
associação. A projeção conserva uma tarefa por produto, inclusive quando
outra descoberta já contém a versão. O servidor resolve a tarefa somente
quando a associação real e o MY canônico são confirmados; a verificação
visual de nome canônico não a oculta antecipadamente.

Arquivos: `agent-review-projection.ts` e regressão isolada
`legacy-product-mmv-review.test.ts`. O teste novo, lint dos arquivos
afetados, Prettier do teste, `pnpm typecheck` e `pnpm build` passaram.
`pnpm lint`, `pnpm test` e `pnpm format:check` globais foram executados,
mas têm falhas preexistentes: 55 warnings Web, seis asserts core e 225
arquivos fora de padrão, respectivamente. O arquivo antigo de testes
da projeção tem três asserts preexistentes que falham; não foi alterado.
Node local 24.18.0, requisito do projeto 22.x; lockfile preservado.

O hotfix SQL e as auditorias estão no worktree/branch
`legacy-mmv-reconciliation` / `fix/s28-legacy-mmv-reconciliation`, em
`docs/agents/LEGACY_MMV_RECONCILIATION.md`. A execução natural do Flight
Control e a inspeção visual autenticada permanecem PENDENTES até recibo
específico. Produção e Legacy preservados.

Rollback Web de base: deployment `d6ed9a97-8962-40f0-9f65-72237291924a`
do serviço Web no projeto Railway Compra Car QA.
