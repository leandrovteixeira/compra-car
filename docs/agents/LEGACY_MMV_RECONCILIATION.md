# Sprint 28 — reconciliação de produtos existentes (QA)

Estado: migration aplicada e Web SUCCESS em QA; regressões focadas validadas. O aceite da próxima janela natural está PENDENTE. Uma avaliação ou fixture não substitui o aceite operacional.

## Auditoria e causa raiz

Base Worker: `fix/qa-review-archive-worker` (`c8f35176`); base Web independente: `fix/qa-review-archive-web` (`e62080cc`). O checkout principal é Sprint 10R e suas alterações locais foram preservadas. Produção e `Legacy` não fazem parte desta entrega.

QA confirmado: Supabase `shfsjyjxmgwnlexmdkcs` (Compra Car Staging); Railway projeto Compra Car QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. O ambiente desse projeto Railway se chama `production`; esse nome não designa o projeto Compra Car Production, que não foi modificado.

1. `qa_s28h_hour` identifica `MMV_DISCOVERY_REQUIRED` em produtos ativos sem MMV, mas apenas chama os avaliadores de Spec/Price. `qa_s28h_gap` retorna `IDENTITY_OR_MY_REQUIRED`; esse retorno não materializa trabalho de identidade.
2. A seleção FIPE/MY de `claim_next_agent_job` começa em `catalog_mmvs`. Produtos sem associação ficam fora dessa seleção. `apply_catalog_mmv_model_year` já reutiliza produtos pelo contrato de identidade/MY, mas precisa primeiro de MMV e proposta MY aprováveis.
3. O handoff `classified-sources` parte de execução Brand concluída e possui caminho específico Ford. O handoff semântico parte de evento de fonte/execução Brand. Nenhum é uma fila genérica de lacunas de produtos existentes.
4. `qa_s28_conflict` investiga um subconjunto de achados ativos com estrutura/evidência específica. O arquivamento corretamente exclui os achados históricos. Remover essa exclusão ressuscitaria o histórico e não resolveria a falta de um produtor de trabalho atual.
5. `s27_operator_link_existing_mmv` registra a decisão e a relação achado/MMV; isoladamente não associa o produto legado. A nova avaliação do produto observa a resolução canônica e só aplica associação comprovada, preservando os controles.
6. A Web suprime ambiguidades quando conhece o nome da versão. Conhecer um nome não resolve a obrigação de associação de um produto/MY específico. A projeção agora preserva esses casos por `productId`; a resolução vem do estado real no servidor.
7. Logs anteriores ao deploy (11:59 UTC em 27/12) já mostram `AGENT_JOB_CLAIM_FAILED`, `57014`, `FIPE_PROPOSAL`, cerca de 8,2s. O bloco FIPE/MY calculava propostas antes do `LIMIT`. O bootstrap Brand também recalculava `qa_s28g_enabled_since` dentro da busca de jobs históricos. A seleção agora limita dois MMVs antes das propostas e materializa a ativação uma vez por conector.

## Decisão arquitetural

Reutilizar o padrão determinístico de `qa_s28h_apply`: a execução local ao Planner registra job/run/recibo concluídos, sem transporte de IA. Não há novo processo Worker nem RPC de despacho manual. A fila de avaliação (`qa_legacy_mmv_reconciliations`) guarda a obrigação por produto, evidência estável, próxima avaliação, tentativa, job e finding. Uma outbox de marcas invalida apenas dependências alteradas.

Cada poll seleciona até oito produtos por ordem estável, antes de ler evidências ou calcular fingerprints. O lote tem limite adicional de tempo de um segundo entre alvos. A associação usa locks de produto/MMV e a trava global já existente. Uma execução não deixa job pendente entre transações. Erros por alvo têm SQLSTATE, backoff e teto de três tentativas; `57014` encerra o lote atual, preservando o recibo de falha e permitindo o progresso dos outros alvos nos próximos polls.

A seleção FIPE/MY possui checkpoint próprio por MMV. São no máximo dois MMVs por poll, com rotação estável, invalidação por evidência/decisão e espera até a próxima janela após avaliação. Não há cálculo de proposta ou fingerprint no filtro anterior ao `LIMIT`. Os contratos de materialização, idempotência, preflight, orçamento e publicação existentes continuam sendo usados.

### Identidade e evidência

- `EXACT_MATCH`: marca, modelo e versão exatos (apenas caixa/espaçamento), ou alias confirmado por decisão; proveniência canônica aprovada; MY canônico ativo; ausência de outro produto no mesmo MMV/MY e de conflito explícito de configuração. Apenas `products.mmv_id` é atualizado.
- `NEW_CANONICAL_MMV`: extração oficial completa, sem alertas, correspondente à identidade comercial existente. Em modo SUPERVISED produz `NEW_VERSION` pelo contrato atual; a aprovação cria/reutiliza MMV transacionalmente. O ano não integra a chave MMV.
- `REVIEW_REQUIRED`: ambiguidade, configuração contraditória, MY/proveniência ausentes ou conflito de produto. Um finding atual contém condição por produto, fingerprint e referências das evidências originais. Nunca altera identidade por similaridade textual.
- `AWAITING_SOURCE`: sem evidência oficial suficiente. Há execução/recibo da lacuna, mas nenhum finding repetitivo. Reavalia nas janelas e após nova evidência persistida pelo fluxo oficial. Este materializador não faz crawling ou investigação paga própria.

Fontes são limitadas antes da leitura, precisam pertencer a domínio/subdomínio de conector oficial ativo e são preservadas por ID/fingerprint/trecho. IDs de nova captura e timestamps não alteram sozinhos a versão da condição. Uma fonte histórica pode ser lida como evidência para uma avaliação atual; seu finding/decisão arquivados nunca voltam a ser tarefa ativa.

Se o MMV está confirmado mas falta MY, só há proposta MY quando a evidência estabelece explicitamente o ano existente e respeita a política forward-only. Não se transfere MY da página, de outro produto ou do nome do arquivo. A aprovação usa o RPC MY existente, que associa o mesmo produto sem recriá-lo. O estado atual de QA permite enriquecimento após mapping FIPE confirmado **ou** MY oficial revisado; essa exceção já existente foi preservada. FIPE ausente continua elegível para descoberta independente.

Decisões específicas do produto verificam a versão corrente da avaliação antes de gravar voto. Uma mudança de identidade/evidência invalida a aprovação antiga. Uma associação confirmada resolve a obrigação operacional sem inventar decisão humana. Revisões, evidências, relações canônicas e alterações relevantes acordam a avaliação e invalidam o checkpoint de enriquecimento, sem alterar cadência, switches, perfil ou orçamento.

## Cobertura avaliada antes do deploy

Resultados de avaliação determinística, **não vínculos ou execuções operacionais**:

| Marca habilitada | Ativos sem MMV | Revisão | Aguardando fonte |
| --- | ---: | ---: | ---: |
| GWM | 10 | 9 | 1 |
| Jeep | 17 | 11 | 6 |
| Volkswagen (`VW`) | 7 | 7 | 0 |
| BAIC | 0 | 0 | 0 |
| Kia | 0 | 0 | 0 |

Os outros 145 dos 179 produtos sem MMV estão em marcas desabilitadas e não são executados. Ford permanece OFF. O relatório `s28-legacy-mmv-coverage-dry-run.json` contém o resultado separado de cada produto, inclusive os dez GWM.

Ora 5, produto 1173: `REVIEW_REQUIRED`, motivo `OFFICIAL_EVIDENCE_DOES_NOT_ESTABLISH_LEGACY_TRIM`. As fontes estabelecem o modelo, mas não provam BEV como denominação comercial de versão. Preservados MY2027, 151 specs e preço ausente. Não houve criação de MMV, vínculo ou MSRP para esse produto durante as regressões. Price/Spec exigem resolução canônica, não só a geração de um candidato.

## Validação executada

Quatro regressões SQL em QA com ROLLBACK integral dos dados de teste:

1. `legacy-mmv-reconciliation-rollback.sql`: execução limitada, GWM x10, revisão atual, deduplicação após rejeição, reutilização de MMV/MY aprovados e preservação de produtos, specs, preços, finanças, política e arquivo.
2. `legacy-mmv-review-journey-rollback.sql`: **fixture sintética** sem MMV → proposta/revisão → aprovação canônica → revisão MY → mesmo produto associado → FIPE elegível + pré-requisitos de Spec/Price satisfeitos. Confirma recusa de aprovação após mudança do produto e recusa de associação cruzando MY. Kia real com view de preços TEMP vazia demonstra preço ausente sem remover preço canônico.
3. `legacy-mmv-failure-isolation-rollback.sql`: `57014` sintético isolado, outros alvos progridem, backoff e teto de três tentativas.
4. `legacy-mmv-poll-performance-rollback.sql`: cinco polls reais do Planner, com janela simulada e ROLLBACK. Tempos: 4331, 2743, 2845, 3121, 2788 ms; 34 avaliações e nenhum erro, limite por statement 8s. São regressões, não recibos da janela natural.

Web: teste novo `legacy-product-mmv-review.test.ts` passou; lint dos dois arquivos afetados e Prettier do teste novo passaram. `pnpm typecheck` e `pnpm build` passaram nas duas bases.

Checks globais executados com limitações preexistentes, sem expandir o hotfix para corrigir arquivos alheios:

- Worker `pnpm lint`: sete erros em arquivos core inalterados; `pnpm test`: 10 falhas/1627 passes no core; `pnpm format:check`: 404 arquivos fora de padrão.
- Web `pnpm lint`: 55 warnings em arquivos inalterados (`--max-warnings=0`); `pnpm test`: seis falhas/1124 passes no core; `pnpm format:check`: 225 arquivos fora de padrão. O arquivo de projeção existente tem três testes antigos que falham; a regressão nova isolada passou.
- Node local é 24.18.0; o repositório pede 22.x. pnpm 10.34.5 e lockfiles preservados. As primeiras tentativas de build/test no sandbox falharam por `spawn EPERM`; repetidas com permissão de subprocessos. Build passou; as falhas de testes descritas acima são asserts de base.

Advisors consultados antes do deploy: avisos preexistentes de extensões, funções/auth e tabelas internas sem policy. Novas tabelas têm RLS, permissões mínimas e funções internas sem EXECUTE para anon/authenticated/service_role; não são endpoints públicos.

## Baseline e rollback

`s28-legacy-mmv-preflight.json` registra checksums/contagens de 34 tabelas, arquivo, finanças, controles e cobertura às 12:27:23 UTC. O registro não contém chaves ou credenciais. Baseline: 376 produtos, 209 ativos, 179 ativos sem MMV. Os testes usam fixtures revertidas; não são importação de veículos, evidências ou preços reais.

Rollback: aplicar **somente em QA** `scripts/agents/test/legacy-mmv-disable-rollback.sql`, que restaura os corpos anteriores das funções alteradas e remove os novos triggers. Mantém tabelas/recibos, vínculos válidos, decisões e dados para auditoria; não desfaz aprovação humana nem remove produto. Web: restaurar deployment `d6ed9a97-8962-40f0-9f65-72237291924a`. Worker não precisa de novo binário para a execução determinística SQL; seu deployment de base é `32765a83-f508-4835-992f-b2b7278f5f9a`.

## Pendências de aceite

- Registrar deploy QA, auditoria posterior e logs de polls naturais.
- Observar a próxima janela natural de 27/12 às 12h BRT (15h UTC), sem despacho SQL manual e sem antecipar trabalho pago.
- Registrar jobs/achados efetivamente executados, vínculos, MMVs criados/reutilizados, gaps Spec/Price e custo nessa janela.
- Resolver por evidência/decisão legítima as identidades ainda incertas, inclusive Ora 5; a fixture de jornada não substitui esse aceite.
- Inspeção visual autenticada da fila e verificação sob carga de longo prazo permanecem pendentes até recibo específico.

## Publicação QA e auditoria posterior — 27/12/2026

Migration aplicada pelo conector Supabase às 13:06 UTC: versão remota
`20261227130608`, nome `qa_legacy_product_mmv_reconciliation`. O arquivo
local foi alinhado com a versão efetivamente registrada, substituindo o
timestamp de criação local da CLI. Commit de implementação Worker/SQL:
`4e5f88a7`; a mudança de nome posterior é apenas alinhamento de histórico.

Web: commit testado `6298a57fa4cb50aa3882b6b03de421878894840c`, branch
`fix/s28-legacy-mmv-web`, deployment iniciado
`6aad2559-c393-44e7-a68c-4cb1281ea9b6`. A CLI local recusou o upload por
OAuth expirado (`invalid_grant`); o conector Railway autenticado publicou
a mesma branch no serviço Web do projeto QA. Nenhuma configuração do
projeto de produção foi alterada. A source do serviço QA agora acompanha
essa branch; rollback inclui restaurar a source anterior
`fix/qa-review-archive-web`, além de restaurar o deployment se necessário.

Após a migration, o Worker existente avançou naturalmente por 22 checks
canônicos, sem erro, e concluiu duas execuções determinísticas de Price
`official-panel` (`4432e18b-9ee2-4104-81c3-a7bddacd88bc` e
`64aa619e-e7f3-4c5c-95ee-b73bb4793818`, estado RESOLVED). Não são execuções
de reconciliação de produtos sem MMV. Nenhum job foi despachado manualmente.

Logs Railway entre 13:06:20 e 13:07:51 UTC: zero
`AGENT_JOB_CLAIM_FAILED`; o último erro observado, 13:06:11 UTC, pertence
à chamada anterior/em curso durante a aplicação. Essa janela curta
comprova retomada inicial, não estabilidade de longo prazo.

`s28-legacy-mmv-postflight.json` registra auditoria posterior. Comparados
os 34 conjuntos do baseline, somente jobs (+2), runs (+2) e metadados das
janelas mudaram. Produtos, associações MMV, MMVs, MY, FIPE, 49.638 specs,
830 registros de preço, decisões/revisões, política e reservas/spend
mantiveram contagens e checksums. Novas funções internas não possuem
EXECUTE para anon/authenticated/service_role. Arquivo continua APPLIED.

Até esse recibo, jobs de reconciliação operacional: **zero**, aguardando
a janela MMV natural das 12h BRT. Portanto vínculos, MMVs criados/reusados
e novas revisões operacionais de reconciliação ainda não são resultados
demonstrados. Ora 5 segue sem MMV, com MY2027, 151 specs e sem MSRP;
BAIC 1296/1297 e Kia 1233/1234 continuam intactos. Custo adicional de IA
registrado no período: zero (reservas e eventos de uso preservados).

Confirmação final Web: deployment `f311189e-ba02-4d60-beeb-bfff04fd4442`
SUCCESS às 13:12:09 UTC, mesmo commit `6298a57f`. O primeiro deployment
`6aad2559-c393-44e7-a68c-4cb1281ea9b6` foi recusado pelo guard porque o
startCommand ainda fixava o SHA antigo. Apenas o SHA esperado foi alinhado
com `6298a57fa4cb50aa3882b6b03de421878894840c`; os demais controles de
startup foram preservados. Log: `QA_FLIGHT_START revision=696 mode=SUPERVISED paused=false`,
seguido de Next Ready em 411 ms. Em rollback, o SHA esperado deve voltar
a corresponder ao commit restaurado (`74a41029a5a712a6e8ca63c6e9aa8d58e5f56b85`
para o deployment de base), junto da source/deployment; não remover o guard.

A consulta de logs até 13:12:58 UTC continuou sem erro de claim após
13:06:20 UTC. A jornada sintética foi repetida contra as funções já
implantadas e passou com ROLLBACK. As tentativas externas de leitura HTTP
da máquina local foram inconclusivas por bloqueio do proxy local; a
confirmação de saúde disponível é o SUCCESS/healthcheck da Railway e o
startup do container. Inspeção visual autenticada permanece PENDENTE.
