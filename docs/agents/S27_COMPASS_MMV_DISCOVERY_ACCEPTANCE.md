# Sprint 27 — Aceite do Jeep Compass no MMV Discovery

Atualização de 2026-12-05: a continuação local implementa planejamento de deduplicação entre snapshots, projeção para revisão individual e guards compartilhados dos RPCs. Resultados atuais, comparação com o checkpoint e gates ainda pendentes estão em [S27_REVIEW_INTEGRATION_ACCEPTANCE.md](S27_REVIEW_INTEGRATION_ACCEPTANCE.md). Os parágrafos abaixo descrevem o checkpoint anterior; não são autorização de ativação.

O adaptador local converte a captura consolidada em um `AgentRunBundle` do MMV Discovery pelo mapper existente. As cinco observações são `AMBIGUOUS_MMV` para revisão. Elas não trazem proposta de aplicação direta, produto associado, identidade resolvida ou job. O arquivo gerado é um dry-run. A entrega não grava no QA.

| Versão MY2027 | MVS | Motor e propulsão | Tração | Produtos legados MY2026 ativo / inativo |
| --- | --- | --- | --- | --- |
| Sport Flex | 675CA21 | TurboFlex T270, ICE, AT6 | Pendente na evidência específica da versão | 1060 / 979 |
| Longitude Flex | 675CD21 | TurboFlex T270, ICE, AT6 | Pendente na evidência específica da versão | 1061 / 980 |
| Blackhawk Hurricane Flex | 6751LZ1 | Hurricane TurboFlex 272 cv, ICE, AT9 | 4x4 | 1063 / 982 |
| Longitude Night Eagle MHEV | 675CD01 | TurboFlex MHEV 48 V, AT6 | 4x2 | Nenhum equivalente localizado |
| Série S MHEV | 675CJ01 | TurboFlex MHEV 48 V, AT6 | 4x2 | 1062 / 981, ambos TGDI sem MHEV confirmado |

Os oito produtos legados tinham `mmv_id` nulo no SELECT de QA. A situação ativa não distingue identidade. A URL de entrada registrada pela captura é a mesma para as cinco seleções. O adaptador exige o par MVS/rótulo exato e a URL original da resposta de equipamentos com o próprio MVS, mercado BR e ano 2027. A notícia oficial corrobora as famílias de motorização e distingue as duas MHEV da Hurricane 4x4. Cilindrada numérica e ano de produção não são inferidos dos legados. [Comunicado Jeep MY2027](https://www.media.stellantis.com/br-pt/jeep/press/jeep-compass-2027-estreia-motorizacao-mhev-de-48v-amplia-eficiencia-e-reforca-tecnologia-seguranca-e-vocacao-4x4)

O fingerprint lógico é específico por mercado, marca, modelo, MVS e MY. O mesmo snapshot produz os mesmos IDs de execução, findings e evidências, inclusive após reordenar as entradas. Um snapshot diferente pode gerar nova execução. Antes da publicação futura, comparar o fingerprint e o assunto com achados e casos abertos existentes. A constraint do Agent Platform é por execução e fingerprint. Ainda é necessário validar deduplicação da fila entre snapshots diferentes em QA.

O SELECT encontrou zero MMVs canônicos Compass e 12 findings anteriores para o modelo. Nenhum dos 12 tinha MVS registrado ou MY2027 em `structuredCandidate`. Os achados prévios de Blackhawk, Sport, Longitude e Série S são contexto para a decisão e não comprovam identidade MY2027. O dry-run da captura real produziu cinco findings e 15 registros de evidência.

Para reproduzir o dry-run, executar em `scripts/agents` com a captura consolidada, o snapshot SELECT de identidades e um caminho de saída novo.

```powershell
node --import tsx ./configurator/configurator-compass-mmv-discovery.ts $captura $snapshot $saida
```

## Aceite da fila

| Etapa | Condição de entrada | Critério de aceite |
| --- | --- | --- |
| MMV | Jeep BR ativa e captura integral validada por versão | Cinco achados independentes. Revisar os oito IDs legados e resolver cada MVS no fluxo canônico. Exigir identificação única e decisão autorizada. Um finding ambíguo não habilita o botão de aplicação de `STAGE_MMV_IDENTITIES`. Validar a promoção manual pelo fluxo MMV existente antes de abrir o piloto. |
| FIPE | MMV canônico ativo confirmado, revisão de lançamento aceita e nenhum conflito de identidade | Encaminhar apenas o UUID confirmado pelo fluxo existente. Confirmar no máximo um job aberto por alvo. O dispatcher real pode ser acionado pela revisão de lançamento e usa `allowPaidMy=false` nesse caminho. Comparar código e referência com resultado oficial do MY2027. |
| MY | Mapeamento FIPE confirmado exatamente para MY2027 | Confirmar o ano no MMV e identificar um produto ativo elegível. Conferir ausência de reaproveitamento indevido de MY2026 e manter casos conflitantes pendentes. |
| Spec | Produto único, MMV/MY confirmados e evidência revisável | Validar alias global sem vínculo, vínculo individual sem propagação e rollback de Ambos. Manter a flag desligada até o aceite separado. |

Controles preservados no código e na operação desta etapa: `CANONICAL_SPEC_REVIEW_ENABLED=false` e `HOSTED_EGRESS_UNVERIFIED`. Nenhum dispatcher foi chamado.

## Regressão local

TypeScript, build, lint dos três arquivos TypeScript alterados e 124 testes do configurador passaram, incluindo Chrome com rede sintética. Os testes cobrem os cinco pares MVS/rótulo, trocas de evidência entre versões, transmissão incompatível, lote incompleto e repetição na fila em memória. As verificações globais mantiveram as contagens do checkpoint: seis erros de lint em core, 13 falhas de teste em core e 996 arquivos fora do padrão de formatação. Os dois arquivos TypeScript novos passam no Prettier.

## Sobreposição dos RPCs de Spec

O SELECT de `pg_proc` em QA retornou `s27_operator_spec_decision` com EXECUTE restrito a postgres e service_role. `s27_commit_spec_review` permanece como rascunho no PR. O fluxo de documentos exige `UNMATCHED_SPEC` e execução de caixa de entrada, aceita perfis ativos admin ou master, valida o documento e pode aprender alias binário ou numérico. O rascunho exige caso versionado, fingerprint, recibo idempotente e finding `SEMANTIC_SPEC_REVIEW`. Sua autorização se limita a admin ativo e toma lock de leitura no perfil. A materialização da captura propõe apenas aliases binários atestados. A aprendizagem nos dois caminhos grava globalmente em `spec_field_aliases`; Aprender isolado não vincula um produto.

A colisão entre caminhos segue como bloqueador de ativação. As normalizações de alias divergem, os advisory locks usam chaves e seeds diferentes, e os recortes de conflito têm escopos diferentes. A revisão do fluxo de documentos também deve alinhar o tratamento de campos JSON ausentes com os testes de elegibilidade que falham de forma fechada. Antes de coexistência em escrita, definir a política admin/master, estabelecer normalização e serialização compartilhadas para os aliases, e executar testes de duas sessões com alvo igual e divergente, replay com decisão diferente e rollback de Ambos. A auditoria não aplicou SQL em QA.

O [gate SELECT](S27_QA_SCHEMA_READONLY_GATE.sql) passou em 6 de 6 verificações de metadados. Uma consulta adicional confirmou zero grants efetivos de UPDATE para anon e authenticated nas cinco tabelas de escrita. A ação web do rascunho obtém o ator do perfil da sessão com `requireRole('admin')`. Validar em ambiente descartável a rejeição de substituição de identidade e a segurança dos caminhos que usam o cliente privilegiado. As pendências de clone integral, escritores concorrentes e materialização confiável continuam registradas na [auditoria de esquema](S27_QA_SCHEMA_READONLY_AUDIT_20261204.md).
