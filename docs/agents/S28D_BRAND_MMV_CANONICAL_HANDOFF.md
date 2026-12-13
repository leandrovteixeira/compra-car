# 28D — Brand → MMV: handoff canônico por evidência oficial

13/12/2026. Branch `fix/s28d-brand-mmv-handoff`. Exclusivamente Ford/QA.

## Diagnóstico e classificação

O run Brand `8fb57cf7-fafd-44f0-9997-e8fe3043eaea` verificou13 páginas e propôs24
fontes no finding `17a1925e-1764-452a-8c06-885ba53ade97`. Os recibos continham
URL, nome derivado da rota e sinais genéricos, com `candidateOnly=true`. Não
continham candidatos MMV extraídos do conteúdo. Os snapshots guardavam hashes,
sem os corpos dessas páginas. O MMV não recebeu um handoff dessas identidades.
O planner exigia um finding Brand aceito e o transporte MMV comum era pago.
MMV estava OFF durante o piloto. Ford OFF e pausa posteriores não explicam
retroativamente a ausência de integração.

Os CONNECTOR_DRIFT anteriores continuam pendentes. Domínios e alterações
sensíveis do conector continuam em Revisões. Ler uma URL HTTPS dentro da origem
Ford já qualificada não exige aprovação por URL nem ativa o conector proposto.

O Brand agora confronta campos visíveis com JSON publicado, sem executar scripts.
Ranger permite leitura literal de modelo e versão; ano do destaque divergente do
título mantém MY indeterminado. Transit Furgão apresenta conflito com E-Transit
no JSON. Minibus Vidrada possui rótulos divergentes; isso não bloqueia as versões
inequívocas do mesmo documento. “Nova” só é removido quando os nomes publicados
de todas as versões corroboram o mesmo modelo base. PDFs e páginas auxiliares
preservam tipo/hash/recibo, sem inventar identidade pelo nome do arquivo.

## Integração e aplicação

O run Brand entrega `classifiedSources` com URL, tipo, hash, snapshot, modelo,
versões literais, observações MY, localização da prova e motivos de ambiguidade.
`MMV_DISCOVERY/provider=classified-sources` consome esse resultado, sem pesquisa
ou SDK. Reutiliza identidade exata e propõe Revisão quando um descritor mais rico
puder representar um MMV existente. Fingerprint semântico ignora nonce, timestamp
e ordem dos cards; ambiguidades iguais reutilizam findings anteriores.

O mesmo `claim_next_agent_job` materializa Brand e depois MMV na fila atual.
Switches, modo, pausa, concorrência e admissão permanecem autoridades. Depois,
o ciclo existente reavalia FIPE/MY. Apenas MY explicitamente comprovado entra no
snapshot reutilizável; os três MY Ford anteriores mantiveram os fingerprints
após a migração. Spec/Price continuam com dependências independentes.

`apply_catalog_mmvs` preserva o caminho manual e acrescenta aplicação vinculada
a job RUNNING, ator Admin/Master ativo, run completo, fingerprint congelado e
prova literal em snapshot HTTP200/hash correspondente. Aplicação e recibo são
atômicos e idempotentes. Item sem prova desfaz toda a proposta. Identidade existente
não sofre mudança de atributos ou timestamp. Novos MMVs usam visibilidade privada
padrão, sem criar produtos ou publicar MY/preços. O finding Brand é a referência
real de origem; run MMV e recibo registram a classificação automática.
Não são inseridos ACCEPT humanos nem aprovações de CONNECTOR_DRIFT.

O adaptador é exposto por subpath de servidor, preservando o middleware Edge.
Nenhuma página, fila, agente ou mecanismo financeiro foi criado.

## Validação prévia

34 testes novos:18 do classificador,10 do adapter e6 do Worker. Regressões de
MY/Price/MMV/transportes/Spec executadas. Uma falha em
`mmv-discovery-identity.test.ts` também foi reproduzida na versão anterior do
Worker. A modalidade nova exige versão literal e não usa a observação sem versão
discutida naquele teste. Gates globais e resultados finais são detalhados ao fechar.

PostgreSQL17 isolado comprovou Brand OFF/ON → MMV OFF/ON → nenhum job duplicado,
aplicação, rollback integral, recuperação idempotente, ator/fingerprint/pausa,
sem mutação financeira ou review humano. QA real/service_role passou a prova com
rollback após adequar o fixture às constraints e ao editor de política vigentes.
Nenhum dado sintético foi mantido ou contado como operação.

Typecheck9 pacotes e build passaram. O build detectou um export de servidor
alcançando o Edge; a fronteira foi corrigida e recompilada. Lint alterado passou.

Migração QA:`20261213214652_qa_s28d_brand_mmv_canonical_handoff.sql`.
Baseline: revisão164 DISABLED/pausada/GateOFF;20 MMVs,363 produtos,8 vínculosMY,
1367 findings,36 reviews e100 eventos de uso. Hash das63 reservas:
`5ab2ac3e6b8337ebaac61dbe006121b5`. Três UNKNOWN Price:US$0,009131 preservados.

## Operação real — 13/12/2026, America/Sao_Paulo

Worker `b19f8878-cfea-49b8-a6ef-d3b79d4ab5eb` SUCCESS,
commit `e0b8d52ddceca40dce9fcca04a0be413e3c75c7f`. Node22.24.0;
todos os gates focados remotos passaram:200 testes em34 arquivos e quatro typechecks.
Inicialização comprovou `QA_GATE_POSTFLIGHT WORKER OFF providerAttempts=0`.
Não houve alteração na Web durante a execução operacional. A correção posterior,
isolada, de projeção de conflitos é descrita abaixo.

### Linha do tempo

| Horário local | Estágio | Estado e resultado |
| --- | --- | --- |
| 19:10:32–19:10:55 | Brand | Executado;24 fontes,17 versões literais,2 fontes ambíguas,12 sem identidade extraída nesta modalidade,0 indisponíveis. |
| 19:10:56–19:11:04 | MMV | Executado;6 identidades reutilizadas,10 criadas,3 ambiguidades para Revisões. |
| 19:11:04–19:12:57 | FIPE |10 jobs executados;153 requisições HTTP,91 observações de valores;31 registros históricos com fetched_at na janela, sem afirmar31 inserções novas. |
| 19:11:07–19:13:01 | MY |9 jobs executados usando evidências classificadas;3 propostas MY2027 e6 MY2026. |
| Após cada conclusão | Spec/Price | Reavaliados; sem produto/MY canônico aplicado para os10 novos MMVs. Switches desligados no lote; nenhuma execução ou inferência paga. |
| 19:13:50 | Encerramento | Revisão184 DISABLED,pausada,FordOFF,GateOFF,0 jobs abertos;0 trabalho determinístico novo elegível. |

O dispatcher produziu todos os21 jobs pela fila compartilhada; nenhuma inserção
manual de job ou aprovação individual. Concorrência máxima medida:1. Nenhum job
de outra marca. Brand/MMV/FIPE/MY estavam ON somente para Ford, em SUPERVISED,
com GateOFF; os quatro demais agentes ficaram OFF durante o lote.
As oito configurações anteriores foram restauradas após a pausa.

As24 fontes e provas literais, incluindo URL/tipo/MY/hash/snapshot e motivos,
estão em [S28D_FORD_CLASSIFIED_SOURCES.json](evidence/S28D_FORD_CLASSIFIED_SOURCES.json).
As14 páginas MODEL_PAGE tiveram captura HTTP200 para a classificação de conteúdo;
os recibos anteriores orientaram a seleção, sem repetir pesquisa paga.
Três PDFs e demais auxiliares reaproveitam metadados/snapshots; a modalidade não
extrai identidades de PDFs nem as deduz de nomes/URLs. Isso é limite explícito,
não prova de que seus conteúdos não tenham identidade.

### MMVs efetivamente aplicados

| Modelo | Versão literal | ID canônico |
| --- | --- | --- |
| E-Transit Furgão | L3H3 350L | `afebc4da-4e46-45ee-95bd-f17136532368` |
| Transit Chassi | 350E MT | `cd94dc09-ed94-4975-962d-3a95729de4e8` |
| Transit Chassi | 470E MT | `e16cfeff-672e-4940-aab0-f604c41ef541` |
| Transit City | Chassi L2H1 | `fdcf26f8-9342-4570-9a51-4a7a8e54b2c4` |
| Transit City | Furgão L1H1 | `e1b26213-18ff-43be-bac7-3a541218a86e` |
| Transit City | Furgão L2H2 | `00462186-659f-4ea9-90f3-ce887d814dee` |
| Transit Minibus | 410L 14+1 AT | `ffd9adb5-df5c-44d7-80ca-f96a675c2d07` |
| Transit Minibus | 410L 14+1 MT | `f87c28a4-42b1-4856-9fb0-a190e72873fc` |
| Transit Minibus | 460E 17+1 AT | `52e3e631-d15d-424e-af80-9625a6db5093` |
| Transit Minibus | 460E 17+1 MT | `8dc7a055-4f5d-45b8-9645-b854d1cabe80` |

Reutilizadas as seis Ranger XL CH/CS/CD MT/AT, sem atualizar atributos/timestamps.
A XLS2.0 Diesel4x4AT não foi criada: pode corresponder à XLS2.04x4 existente.
A divergência Furgão/E-Transit não foi resolvida por extrapolação; os quatro
rótulos Vidrada ficaram fora da aplicação. Oito versões antigas propostas de
Minibus não são oito identidades canônicas aprovadas; a prova literal atual
originou somente as quatro versões não conflitantes.

### Jobs reais

| Agente | Alvo | Job | Estado |
| --- | --- | --- | --- |
| BRAND_CONNECTOR | Ford/fontes | `e37cf81e-c88b-4bce-9f17-b8e32f745808` | COMPLETED |
| MMV_DISCOVERY | Ford/fontes | `0bd9239d-70d3-46b8-beca-928d44a763fc` | COMPLETED |
| FIPE_DISCOVERY | Transit City Furgão L2H2 | `37c9b440-fe55-4086-bfc3-43b122980452` | COMPLETED |
| PRODUCT_YEAR | Transit City Furgão L2H2 | `92278c82-a76c-42d3-b3f4-751011201972` | COMPLETED |
| FIPE_DISCOVERY | Transit Minibus 460E 17+1 AT | `3f8d4f5e-159f-4887-8dfb-d9d4ffd9edf6` | COMPLETED |
| PRODUCT_YEAR | Transit Minibus 460E 17+1 AT | `466443da-caca-4cea-93fa-475a871b957c` | COMPLETED |
| FIPE_DISCOVERY | Transit Minibus 460E 17+1 MT | `b1de80a7-3613-4dcb-83a9-feb6967b74ff` | COMPLETED |
| PRODUCT_YEAR | Transit Minibus 460E 17+1 MT | `5768d3ad-ce59-475f-9b8b-2c5846dfa8ca` | COMPLETED |
| FIPE_DISCOVERY | E-Transit Furgão L3H3 350L | `b5167f78-f322-44c4-83b9-cbe1b063ee93` | COMPLETED |
| FIPE_DISCOVERY | Transit Chassi 350E MT | `421f712b-3d59-40b0-a653-2ecfa666b23b` | COMPLETED |
| PRODUCT_YEAR | Transit Chassi 350E MT | `79dcfffb-c61c-4812-a18b-607176ad186c` | COMPLETED |
| FIPE_DISCOVERY | Transit Chassi 470E MT | `403b6026-7eb0-4668-bd6c-78f24a69d177` | COMPLETED |
| PRODUCT_YEAR | Transit Chassi 470E MT | `920d2446-5b51-472d-9721-76fb5d6a3336` | COMPLETED |
| FIPE_DISCOVERY | Transit City Furgão L1H1 | `e23a7362-b2a8-4445-8422-7df0780211cd` | COMPLETED |
| PRODUCT_YEAR | Transit City Furgão L1H1 | `b7da91e8-c4b8-4f7d-bc3c-31642f9f06b3` | COMPLETED |
| FIPE_DISCOVERY | Transit Minibus 410L 14+1 MT | `3deb9f35-8133-4c42-b1c5-40fdd8f2a347` | COMPLETED |
| PRODUCT_YEAR | Transit Minibus 410L 14+1 MT | `61bfdf0c-cbbf-4fbb-b58b-96b16f967fc6` | COMPLETED |
| FIPE_DISCOVERY | Transit City Chassi L2H1 | `52fe5f97-fc9b-4a43-b68a-481376d6fca4` | COMPLETED |
| PRODUCT_YEAR | Transit City Chassi L2H1 | `9e4bf27c-6966-492c-bbc2-f5fd74010f54` | COMPLETED |
| FIPE_DISCOVERY | Transit Minibus 410L 14+1 AT | `b9a176dc-7aaa-4562-8494-43bb0b87bfb9` | COMPLETED |
| PRODUCT_YEAR | Transit Minibus 410L 14+1 AT | `86464fbc-d6e2-4112-9870-232209538655` | COMPLETED |

Recibos completos de jobs/runs/fingerprints/efeitos:
[S28D_FORD_OPERATION.json](evidence/S28D_FORD_OPERATION.json).

### Findings e dependências

| Tipo | Observação | Finding |
| --- | --- | --- |
| AMBIGUOUS_MMV | Ford Ranger: identidade a reconciliar | `0834a379-864c-4662-aefe-d6e6f8c88334` |
| AMBIGUOUS_MMV | Ford Transit Minibus: identidade a reconciliar | `1d0242e5-a0ea-4dbd-bf90-9e6a891f2dba` |
| AMBIGUOUS_MMV | Ford Transit Furgão: identidade a reconciliar | `08a56567-380d-406d-966d-142470bf3292` |
| FIPE_MODEL_YEAR_CANDIDATE | Ford Ranger — FIPE MY2027 | `81b1eeb3-10d4-4145-b682-3d492c2abd95` |
| FIPE_MODEL_YEAR_CANDIDATE | Ford Ranger — FIPE MY2026 | `da2912fb-123b-4b56-9a3b-378cffe83680` |
| FIPE_MODEL_YEAR_CANDIDATE | Ford Ranger — FIPE MY2024 | `6b4c0bb4-de57-43e3-b52c-eab8bb36ad4a` |
| FIPE_MODEL_YEAR_CANDIDATE | Ford Ranger — FIPE MY2025 | `a913d599-21ca-4f40-88d7-89d8b047ed34` |
| NEW_PRODUCT_YEAR | Ford Transit City Furgão L2H2 — MY2027 | `5b032dae-3b78-4686-bce2-9795481f09ec` |
| NEW_PRODUCT_YEAR | Ford Transit Minibus 460E 17+1 AT — MY2026 | `5cff7946-9f6d-4b82-951b-7738089ec9b2` |
| NEW_PRODUCT_YEAR | Ford Transit Minibus 460E 17+1 MT — MY2026 | `db6c5d36-d726-46f0-905d-a585261b9611` |
| FIPE_MAPPING_CANDIDATE | Ford E-Transit Furgão — FIPE 003514-9 | `ef3a5450-a31e-43d3-8f8e-8291da6800ba` |
| NEW_PRODUCT_YEAR | Ford Transit Chassi 350E MT — MY2026 | `9e2784bf-b187-49af-83f8-890da719caa8` |
| NEW_PRODUCT_YEAR | Ford Transit Chassi 470E MT — MY2026 | `aa7638a0-42b5-4771-a2f2-562612303f6e` |
| NEW_PRODUCT_YEAR | Ford Transit City Furgão L1H1 — MY2027 | `04dac333-4e7a-40b3-a9cc-0553fecd63a5` |
| NEW_PRODUCT_YEAR | Ford Transit Minibus 410L 14+1 MT — MY2026 | `f2e748c9-22f8-4b71-aaa6-f8cbd742d1f0` |
| NEW_PRODUCT_YEAR | Ford Transit City Chassi L2H1 — MY2027 | `897dc407-b9b2-4ab0-a05e-2d5f85394726` |
| NEW_PRODUCT_YEAR | Ford Transit Minibus 410L 14+1 AT — MY2026 | `8b3ca826-36ed-4f6f-8aa9-6c44f3c17aa2` |

Total17:3 AMBIGUOUS_MMV,9 NEW_PRODUCT_YEAR,4 FIPE_MODEL_YEAR_CANDIDATE e1
FIPE_MAPPING_CANDIDATE. Os quatro candidatos MY Ranger vieram do checkpoint
de replanejamento de uma FIPE anterior, reaproveitada sem repetir seu job;
não são quatro novas descobertas pagas. A E-Transit gerou candidato de vínculo
FIPE003514-9; a revisão desse vínculo bloqueia MY naquele MMV.
Não houve fingerprints de findings duplicados.

MY das três Transit City foi comprovado como2027; duas Chassi e quatro Minibus
como2026. São propostas, não anos publicados: continuam sujeitas à aplicação
canônica existente. Nenhuma decisão humana foi fabricada. Produtos363 e vínculos
MY8 permaneceram iguais. O caminho determinístico não autoriza fallback pago.

Os três MY anteriores (RangerCHMT,CHAT,Raptor) não tiveram novos jobs.
Fingerprints após toda a execução continuam respectivamente:
`dc70dc0607478b78f6d926193dd71fb4`,
`3a859ecd98d995fe666da15332ee109e`,
`14ca82e92b7ff95c5930c93c2d4b5e1c`.
Os destaques2027 contradizem títulos2026 em cinco páginas XL; o classificador
preservou as duas observações e não liberou novo MY com essa contradição.
A RangerXLCDMT mostra2026 consistente, mas já possuía identidade/MY e não ganhou
job repetido. Raptor não recebeu nova evidência correspondente.

Spec/Price retornam ausência de proposta para esses novos MMVs porque ainda não
há produto/MY aplicado. Isso antecede avaliação financeira e fonte técnica:
não foram declarados elegíveis por existir apenas uma URL oficial. As fontes
técnicas também precisariam ter aplicabilidade específica validada. Os switches
Spec/PriceOFF constituíram limite adicional explícito deste lote, não uma falha
de transporte. As pendências locais não se tornaram uma pausa global durante
o processamento independente.

Os CONNECTOR_DRIFT históricos continuam pendentes; conector ativo e fingerprint
`3435c83344e09eaf877560e37594de098ef1278fc2c5eafcbe5a6726b0769dac`
inalterados. Não foi aprovada a substituição integral proposta de24 fontes.

### Cobertura, custos e estado final

Catálogo global20→30 MMVs; Ford9→19. Findings1367→1384. Sem publicação de novos
produtos, MY, Specs ou preços. Revisões humanas36→36; eventos de uso100→100.
US$0 de inferência,0 reservas novas. As63 reservas mantiveram exatamente o hash
`5ab2ac3e6b8337ebaac61dbe006121b5`. Três UNKNOWN Price totalizamUS$0,009131,
sem conciliação estimada ou reenvio EX/SX.

Tetos mantidos:US$10/mês,US$1/dia,US$0,50/agente/dia,1 simultâneo e1/marca.
A revisão184 preserva DISABLED/pausa/GateOFF/FordOFF.
Checagens Supabase critical: segurança,performance,saúde completas e sem issues.
Contratos reais de leitura Flight Control passaram com29 marcas,0 incidentes de
replanejamento,0 chamadas ao provedor e0 escritas. Uma execução antecipada desse
probe falhou pois ele exige pausa; após o encerramento a mesma verificação passou.

### Regressão e limitações

34 testes novos passaram (18 core,10 adapter,6 Worker), além das regressões
focadas. Typecheck dos9 pacotes e build passaram. Testes transacionais isolados
e prova service_role real com rollback passaram. Node local24.18 gera aviso
de engine; a implantação executou Node22.24.0.

Gates globais foram executados, mas não estão todos verdes:
lint interrompe em dívida anterior do core; format:check apontou438 arquivos;
pnpm test terminou no core com13 falhas/1594 passes, incluindo timeouts em testes
inalterados. O teste antigo de identidade sem versão também falha na versão
anterior do Worker. Não foi ampliado o escopo para corrigir essas dívidas.
ESLint dos arquivos alterados e diff --check passaram; Legacy sem alterações.

### Projeção das ambiguidades em Revisões

A auditoria encontrou supressão antiga de ambiguidades sem versão quando
existia NEW_MODEL histórico com versões no mesmo modelo. Isso ocultaria Furgão
e Vidrada. Correção pontual em branch Web separada
`fix/s28d-source-conflict-review`, base exata97f7c80a; commit
`6c0bc79be27134eee0e12cfddb133814c9afab60`. Preserva a fila/página, códigos,
deduplicação genérica e decisões humanas. Não altera jobs ou o catálogo.

A projeção pura com os cinco findings QA relevantes mostrou os três conflitos
atuais visíveis. Novo teste passou;20 testes de regressão passaram e3 falhas
antigas foram reproduzidas no commit original da Web. Typecheck/build passaram.
Gates globais da base Web:lint com dívida anterior,6 falhas/1116 passes no core,
format248 arquivos. Nenhuma inspeção visual por navegador é afirmada.
A primeira imagem Web14c2d9ab não continha o artefato.next: o build remoto
encerrou após interpretar o filtro de teste com aspas, sem executar a cadeia
seguinte. O teste foi isolado em arquivo próprio; a republicação executa
o comando completo e exige BUILD_ID não vazio. Deployment Web final:
`4610f2b4-9899-4fc0-b5ed-21c3a8bda81d` SUCCESS, código6c0bc79b.
Gates remotos completos:80 testes passaram e build com BUILD_ID presente.
Inicialização `QA_FLIGHT_START revision=184 mode=DISABLED paused=true`;
endpoint público QA /api/health respondeu HTTP200. A Web anterior0759f64b
foi substituída somente por esta correção pontual, sem mesclar a branch Worker.

Produção e Legacy não receberam alterações. Próximo avanço operacional depende
das revisões canônicas MY/FIPE e da resolução das três ambiguidades; não de
novo controle, nova fila ou aumento de orçamento.
