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

## Operação real

Deployment, fontes, jobs, efeitos canônicos e encerramento: PENDENTE após a
publicação e execução QA. Nenhum resultado de fixture será contado como operação.
