# Sprint 28G — handoff semântico e Kia

20/12/2026. Continuação da Sprint 28G. O Scheduler permanece na branch isolada
`fix/s28g-watcher-scheduler`. Base Worker: `1aafaa0f`, branch `feat/s28g-worker`.
Production, Legacy e alterações preexistentes da pasta principal são preservados.

## Política e baseline

Revisão 650: Kia ON pela UX, SUPERVISED, não pausado, concorrência global 1.
Brand/MMV/FIPE ON e autoRun; MY, Spec e Price OFF globalmente. Nenhuma reativação
ou restauração de política é necessária ou feita pelo código.

[Baseline antes da publicação](S28G_KIA_BEFORE.json): 2 MMVs Niro EX/SX PRESTIGE,
2 produtos ativos (1233/1234), MY2027/PY2026, 0 Specs, 0 preços públicos vigentes,
0 candidatos FIPE, 187 findings históricos. Nenhum job Kia novo após a ativação.

## Implementação

- Captura semântica aditiva, sem modificar os hashes anteriores.
- Destino e histórico por evento; baseline/ruído não recebem consumo fictício.
- Brand → MMV determinístico na fila atual, validando política, marca, fonte
  aprovada, snapshot, fingerprint e recibo pai.
- Exato canônico é reutilizado; identidade literal nova usa Revisões/Apply atual.
- FIPE ausente pode ser pesquisada mesmo com MY canônico; revisões locais não
  bloqueiam a marca. Fontes MY literais alimentam reuso já existente.
- Reinício retoma job determinístico com input/recibo congelado.
- Nenhuma nova autorização paga, mudança nos quatro UNKNOWN ou limites.

[ADR](../architecture/decisions/ADR-028G-SEMANTIC-SOURCE-HANDOFF.md).

## Validação e publicação

34 testes core e 38 testes Worker focados passaram (72). ESLint direcionado passou.
`pnpm typecheck` passou (9 tarefas) e `pnpm build` passou (Next15.5.20).
`pnpm lint` falhou em arquivos existentes fora da mudança (Ford/spec/price/imports).
`pnpm format:check` encontrou 435 arquivos existentes. `pnpm test` foi iniciado,
mas interrompido por saturação durante execução paralela dos checks; nova execução
com concorrência limitada será registrada ao concluir.

Fixtures Vitest e SQL rollback são simulação e não contam como execução real Kia.
O SQL de integração é `scripts/agents/test/s28g-semantic-orchestration-rollback.sql`;
todas as políticas e fixtures desse teste são transitórias e revertidas.
IDs reais, delta, destinos e deploy serão registrados após observar o Worker.

## Dependências legítimas

Os dois CONTENT_CHANGED Jeep sem corpos anteriores continuam desconhecidos e
bloqueados por evidência; os 22 FIRST_OBSERVATION históricos são baselines.
MY/Spec/Price não podem executar enquanto os controles globais estiverem OFF.
Identidades que exigem o contrato existente de review/apply terminam nessa
dependência, sem aprovação automática. Não há findings para simular atividade.
