# 28G · Persistência FIPE em Revisões

21/12/2026 · Compra Car Staging · Migração `20261221142045_qa_s28g_fipe_review.sql`.

A ação administrativa `reviewFipeCandidateAction` envia o candidato, a decisão e o perfil autenticado diretamente a `s26_decide_fipe_candidate`. O caminho por `agent_reviews` também usa a RPC via trigger. A ação direta registra o operador em `agent_fipe_mapping_candidates`. Não se deve inserir um voto adicional para espelhar essa decisão.

O índice único de MMV e código encontrou linhas CANDIDATE. O INSERT ignorou o conflito e a verificação de CONFIRMED lançou FIPE_MAPPING_NOT_PERSISTED, revertendo a decisão. A RPC agora serializa aprovações por MMV e promove somente CANDIDATE, preservando origem, histórico e confirmação anterior. Outro código já confirmado continua bloqueando a aplicação.

A Rio Limited 018102-1 permanece separada. A RPC impede que seja aplicada à SX Prestige. As duas projeções do planejador excluem essa alternativa da pendência da Prestige apenas com 018100-5 confirmado. Nenhum voto é gerado para a edição especial.

## Validação no QA

1. Em Revisões, conferir modelo, versão e código. Usar **Vincular FIPE** somente após aprovação do operador.
2. Conferir ACCEPT com operador, CONFIRMED e dependência APPLIED. A mudança de evidência invalida o checkpoint do job FIPE. O próximo ciclo normal do worker reavalia os produtos sem intervenção no Flight Control.
3. Verificar os resultados por produto. Não disparar inferência para validar o vínculo.

| Versão | MMV | FIPE | Produto ativo 2026/2027 | Resultado na regressão isolada |
| --- | --- | --- | --- | --- |
| EX | 14964f81-910d-4aa6-95af-1e6db5d059f7 | 018099-8 | 1234 | Price exige permissão financeira |
| SX Prestige | 9670764e-ea37-46e0-a24d-9d20da73d9f9 | 018100-5 | 1233 | Price aguarda NEW_PRICE 38d9fe12-b9bb-45ef-a897-970ec83cb349 |

Em ambos, CANONICAL_MY_EXISTS e SPEC_SOURCE_NOT_APPLICABLE. A disponibilidade de fonte verificada, as revisões próprias, os switches e a admissão financeira continuam obrigatórios conforme a etapa.

O teste `scripts/agents/test/s28g-fipe-review-rollback.sql` copia tabelas e funções para a sessão, usa identificadores de teste locais e encerra com rollback. Reproduziu a exceção nos dois pares antes da migração. Depois, verificou reaplicação, autoria, evento único, nó MY, mudança do checkpoint e propostas. As cópias não executam os triggers das tabelas públicas nem o worker. A validação pela UX com aprovação real permanece PENDENTE.
