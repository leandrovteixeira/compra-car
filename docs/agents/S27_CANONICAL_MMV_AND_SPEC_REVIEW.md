# Sprint 27 — Resolução canônica e revisão transacional

## Identidades Compass BR

A captura verificada fornece rótulo comercial, código MVS, MY 2027, URL e data.
Em QA, Brand contém Jeep BR ativo. As consultas anteriores ao catálogo canônico
não localizaram MMVs Compass ou produtos MY2027. A nova consulta encontrou
zero linhas na tabela FIPE de QA. MVS é uma identificação da fabricante. Um
código FIPE validado exige a consulta oficial para a versão e MY de referência.

| Versão | MVS | Encaminhamento de revisão |
| --- | --- | --- |
| Sport Flex | 675CA21 | Reconciliar os registros Sport 1.3 TGDI AT MY2026 |
| Longitude Flex | 675CD21 | Reconciliar os registros Longitude 1.3 TGDI AT MY2026 |
| Blackhawk Hurricane Flex | 6751LZ1 | Reconciliar os registros Blackhawk 2.0 TGDI AT MY2026 |
| Longitude Night Eagle MHEV | 675CD01 | Revisar identidade distinta e propulsão MHEV |
| Serie S MHEV | 675CJ01 | Comparar o MHEV com a linha Serie S 1.3 TGDI AT MY2026 |

Em cada um dos quatro grupos legados, a consulta retornou uma linha ativa e uma
inativa, ambas sem MMV. São candidatos de investigação, com bloqueio de cadastro
automático e sem equivalência presumida entre anos ou motorizações. O roteiro é:

1. Usar Brand ativo e verificar a duplicidade dos candidatos pelo fluxo de
   MMV Discovery e aliases confirmados. Registrar a identidade da fonte.
2. Consultar FIPE por versão no canal oficial e registrar código, período, MY,
   URL e evidência pelo fluxo FIPE Discovery. A tabela vazia em QA deixa os
   cinco códigos pendentes.
3. Conferir o MMV resultante e o MY no fluxo Product Year antes de
   materializar produto. Aplicar o catálogo apenas com aprovação do operador
   e preservar a relação entre produto, MMV, ano e propulsão.

```sh
pnpm --filter @compra-car/agents exec tsx configurator/configurator-mmv-qa-plan.ts capture.json qa-snapshot.json new-plan.json
```

[Consulta oficial FIPE](https://fipe.org.br/pt-br/indices/veiculos)

## Implementação local da revisão

O server action exige `requireRole('admin')`, obtém o ator da sessão e recebe
somente identificadores de seleção, revisão, fingerprint e chave idempotente.
A flag `CANONICAL_SPEC_REVIEW_ENABLED` permanece desativada por padrão.
O adaptador chama a transação proposta em
[S27_CANONICAL_SPEC_REVIEW_DRAFT.sql](S27_CANONICAL_SPEC_REVIEW_DRAFT.sql).
Ela reutiliza `agent_review_cases` e `agent_decision_events` e revalida
administrador ativo, caso WAITING ou POSTPONED, revisão, fingerprint, finding
concluído e substituições por findings mais recentes. Uma repetição idempotente
devolve o recibo. Outra decisão sobre uma revisão encerrada é rejeitada.

O finding transacional deve ser criado pelo servidor com o tipo
`SEMANTIC_SPEC_REVIEW` e um envelope `canonical-spec-review-v1`, contendo
listas `links` e `aliases`. Cada seleção inclui evidência, hash SHA-256
do JSONB textual calculado no PostgreSQL e flags de verificação e conflito.
O servidor que materializar os casos deve preencher isso a partir de evidências
e destinos revisados, com autorização própria. O relatório de 104 cartões
continua sendo uma prévia. Esta entrega não materializa seus grupos em casos
persistidos, nem habilita controles na UI administrativa.

Vincular valida um produto ativo, MMV, MY ativo, rótulo ou alias de versão
confirmado, MVS da evidência e mapeamento FIPE confirmado do mesmo ano. O
valor numérico exige a unidade canônica e precisão compatível. Uma opção
de escala exige família canônica e bloqueia opção simultânea conflitante.
Aprender cria somente um alias GLOBAL tipado já revisado, sem produto. O
incremento suporta aliases binários e numéricos. Aliases de escala continuam
pendentes de um contrato de família e opção. Ambos exige uma única seleção
de vínculo, um alias para o mesmo spec e faz os efeitos e o recibo na mesma
transação. Rejeitar registra o evento e encerra o caso. Valores e aliases
canônicos divergentes provocam rollback. SELECT anônimo ou autenticado
não concede execução do RPC.

O lock de tabela para opções de escala protege a transação da edição legada
que grava sem travar o produto. Meça a contenção em ambiente de ensaio antes
de liberar a flag. O protótipo preserva os valores existentes e recusa
substituições conflitantes. Não habilita CREATE de specs ou MMVs.

## QA e rollback

Primeiro, validar o SQL contra o esquema completo e as políticas atuais em
uma instância descartável compatível. O smoke usa um esquema mínimo e não
substitui esse ensaio. Depois, mediante aprovação, promover a revisão formal
do SQL e testar um caso sintético com a flag desativada. Só depois de
resolver FIPE, MMV/MY e famílias de escala, materializar casos revisados
e ativar o comando para um conjunto controlado de operadores.

Para rollback, desligar a flag, suspender novos casos, revogar o EXECUTE da
função e restaurar a versão anterior do serviço. Preservar o histórico de
decisões. Valores eventualmente aplicados em um piloto futuro exigem revisão
e compensação auditável. Esta etapa não executou deploy, migrations ou
gravações em QA.
