# 28D - Diagnostico e continuidade real Ford

QA apenas. Web original 0759f64b-278b-43d4-bbad-85b2111ae1e6 preservada.
Worker isolado a partir de 43034738. Nenhuma alteracao em Producao/Legacy.

Job original 8ec600b4-2c12-48a1-9790-7e7a0c9b5f55, Ford, SOURCE_MONITOR,
13/12/2026 15:27:37-15:27:47 BRT. Logs e snapshots: 8 fontes, 3 PDF HTTP200,
5 HTML sintetico599; 3 FIRST_OBSERVATION CONFIRMED nao consumidas.

Causa reproduzida: normalizeHtml construiu RegExp com escape de apostrofo
invalido sob flag Unicode. Qualquer corpo HTML/texto chegava a esse SyntaxError,
mas catch convertia a excecao para 599 e perdia status/etapa. Nao ha prova
retrospectiva do HTTP individual dos cinco recibos. GET local atual: todos200.
Classificacao demonstravel: falha interna de normalizacao, nao timeout provado,
URL invalida ou bloqueio HTTP provado. Recibos originais permanecem intactos.

As tres fontes PDF foram recuperadas e seus hashes conferem exatamente com o
piloto. Maverick: 2 paginas, edicao03/2024; Territory: 2 paginas, Titanium AT,
edicao08/2023 no rodape; Ranger: 1 pagina, matriz XL CD/CS/CH MT/AT, motor2.0
170cv/405Nm, MT6/AT6, dimensoes e equipamento separado por coluna. Nenhuma
comprova automaticamente MY2027. Nome de pasta/data HTTP nao define MY.
Conteudo nao foi enviado a MMV: o monitor salva hashes/metadados e eventos,
nao texto extraido, nem AgentRunBundle MMV. O MMV anterior encerrou em05/11.

Durante o piloto, somente Brand foi ligado, depois FIPE/MY. MMV/Spec/Price OFF.
FIPE/MY reusaram trabalhos concluidos com mesmo fingerprint. Cinco escopos
Ford dependem de mapeamento FIPE; Chassi MT/AT e Raptor possuem findings
PRODUCT_YEAR_UNCERTAIN, sem evidencia explicita de MY. Nada autoriza repetir
MY nem atribuir ano pelo nome. Price e Spec dependem de MY canonico; Spec
exige fonte aplicavel e caminho de extracao. Nao ha dependencia Price->Spec.

Falha adicional corrigida: replay Brand deterministico existente estava sujeito
a Gate/reserva como se fosse pago. Excecao limitada ao ramo que retorna antes
do bloco pago e ao parent COMPLETED do mesmo escopo; provider explicito.
Resultado NULL da admissao agora vira false. Teste PostgreSQL e QA rollback
com service_role comprovam replay permitido, pago/parent invalido negados.

Correcao de observabilidade: recibo por URL preservado no job a cada snapshot,
com etapa, HTTP recebido, codigo normalizado, duracao, bytes/hash, snapshot e
estado da evidencia. HTTP4xx/5xx conta indisponibilidade sem virar599; corpo
falho preserva HTTP recebido. Sem mensagens arbitrarias/credenciais/corpos.
Persistencia de snapshot falha preserva recibo de transporte no job.

Validacao: 60 testes focados passaram, typecheck9 pacotes passou; gates globais
lint/test/format possuem divida em codigo nao alterado (13 testes core falharam,
1576 passaram; format435 arquivos). Build passou; operacao final em verificacao.

Resultados reais e encerramento registrados abaixo.

## Oito fontes e recibos individuais

| Fonte oficial                                                                                                                                                              | Snapshot original                    | Piloto                            | Recuperacao                                                                         |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------ | --------------------------------- | ----------------------------------------------------------------------------------- |
| [Compra/configurador](https://www.ford.com.br/compre-o-seu/)                                                                                                               | 3ac68538-fd94-4e39-b35f-4e6d3062f2bc | 599 sintetico, falha interna HTML | HTTP200,115ms;6c39a50a-9346-49af-b55d-9e749b2dce48                                  |
| [Maverick PDF](https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2024/maverick/pdf/fbr-maverick-ficha-tecnica.pdf)                                | 7e2b923e-1ca8-4525-ac4f-a21a2931fee6 | HTTP200,1.401.548 bytes no header | Reaproveitado,hash a3dd14a9723af18449e05091b38ddfc2d6113f535f5ddc88a9086189e5ade46e |
| [Ranger PDF](https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2025/nova-geracao-ranger/update-images/pdf/fbr-nova-ford-ranger-ficha-tecnica.pdf) | 5b439812-f36d-4191-b1ec-ab98bb8d8ab2 | HTTP200,1.304.500 bytes no header | Reaproveitado,hash f02513bb927f0cd6633aa05175aea45bf785d6360acc761b51aa834924cd1c0d |
| [Territory PDF](https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2024/nova-territory/pdf/fbr-territory-2025-ficha-tecnica.pdf)                   | d80745ef-ebde-43a5-b4c8-e308bd2a79ae | HTTP200,3.900.772 bytes no header | Reaproveitado,hash 7f2496daaf7a73c963bf4f31002684dc2e51bd89832f45038a0eaeac725f980d |
| [Rotulagem de seguranca](https://www.ford.com.br/programa-de-rotulagem-veicular-de-seguranca/)                                                                             | 8649f5a3-99fe-44a7-8e69-d891578c233c | 599 sintetico, falha interna HTML | HTTP200,52ms;72f70ecf-c334-4fbe-a651-e128556302a4                                   |
| [Ranger](https://www.ford.com.br/picapes/ranger/)                                                                                                                          | 633627b2-854f-48e2-b9ca-39c820ab5fdf | 599 sintetico, falha interna HTML | HTTP200,72ms;00846504-fcf4-4dc2-b278-58034b807d0c                                   |
| [Comerciais](https://www.ford.com.br/todos-os-veiculos/comerciais/)                                                                                                        | 08846483-a9c9-4067-8a12-2e21d6e20dd3 | 599 sintetico, falha interna HTML | HTTP200,43ms;67de56ef-f4ef-40c2-83e4-58d122c2857a                                   |
| [Indice de veiculos](https://www.ford.com.br/todos-os-veiculos/)                                                                                                           | c7f097c0-6c03-456d-bcfa-88dd20a2a605 | 599 sintetico, falha interna HTML | HTTP200,49ms;923107f0-fb5f-47c3-968a-0a03e2567b81                                   |

Os tamanhos acima sao content-length original, nao tamanho descomprimido.
Nenhuma das cinco foi demonstrada como URL invalida, timeout ou bloqueio HTTP.
A causa original descartada nao permite reconstituir HTTP/erro exato por fonte;
a mesma falha interna foi reproduzida e a recuperacao no Worker provou5/5.

## Recuperacao operacional

Worker inicial corrigido: deployment74ed4b6b-ce44-458d-b9be-7493486e5f97,
codigo34b72726. Job de recuperacao ea3b12a9-a362-470a-a4dc-478bd07fc061
COMPLETED16:54:02-16:54:08 BRT,5 fontes,5 baselines,0 indisponiveis.
Recibos integrais no input.sourceMonitorReceipt; oito eventos FIRST_OBSERVATION
preservados e ainda nao marcados como consumidos pelo MMV.

Replay Brand7c79f94a-9085-4e4b-bd4f-8e098ba3b3e4,run19f739d0-8c7c-483b-81a9-78e664fe7362:
COMPLETED,36 HTTP,11 links encontrados,0 folhas verificadas. Finding
b421c878-e88d-42ea-9c5a-43dbd3e815c1 CONNECTOR_DRIFT,sem ativacao canonica.

Esse replay revelou outra falha real: limite de2 redirects e classificador
ignorando rotas oficiais migradas. Evidencia direta: xl-ch-mt.html -> antiga
URL com barra -> /picapes/ranger/compare-as-versoes/xl-20-ch-4x4-mt/ HTTP200.
XL CH AT exige3 redirects; Transit Chassi termina em /ford-pro/transit-chassi/.
Compre-o-seu tambem era rejeitado como configurador apesar do HTTP200.
Corrigidos reconhecimento de folhas, barra final, label, configurador e limite
finito de4 redirects, sempre com dominio/HTTPS aprovado e sem aceitar homepage.
Testes cobrem a cadeia real e rejeicao de dominio externo.

Worker final publicado:85e88fb7-2081-45e2-b426-d0f74fb0a624 SUCCESS,
codigo0b59a9955b233f29b2a583c7ae888df4acbad7b5. Web QA original preservada.
Novo jobcdbdf3d1-4595-47e5-801b-48e74c8ab17c usa as novas evidencias de destinos
canonicos HTTP200, preservando o job anterior. Resultado e pausa final confirmados abaixo.

## Linha do tempo e classificacao final

| Estagio                   | Estado comprovado                        | Evidencia/motivo                                                                                                                                                                                                          |
| ------------------------- | ---------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Brand original15:27       | Executado parcialmente                   | 8 snapshots;5 falsos599 internos;3 PDFs baselined                                                                                                                                                                         |
| Evidencias16:54           | Executado/reaproveitado                  | 5 HTML recuperados HTTP200;3 PDF com mesmo hash;8 baselines confirmados preservados                                                                                                                                       |
| Brand replay16:54         | Executado                                | job7c79f94a...,findingb421c878...;detectou rotas migradas nao aceitas                                                                                                                                                     |
| Brand recovery17:00-17:01 | Executado                                | jobcdbdf3d1...,run8fb57cf7...;13 folhas verificadas,12 novas propostas,8 configuradores HTTP,7 folhas com valorBRL                                                                                                        |
| MMV                       | Reaproveitado/bloqueado                  | 9 MMVs Ford ativos existentes; Chassi MT ja canonico(CANONICAL_MMV_EXISTS),sem nova descoberta;novo candidato Transit precisa BRAND_REVIEW_RECEIPT_REQUIRED. MMV OFF no piloto;pesquisa paga sem admissao continua vedada |
| FIPE                      | Reaproveitado/bloqueado                  | cache/trabalhos concluidos;5 escopos em FIPE_MAPPING_PENDING,sem repeticao                                                                                                                                                |
| MY                        | Reaproveitado/sem trabalho novo elegivel | 3 jobs COMPLETED com mesmos fingerprints,reavaliados apos recuperacao;findings INSUFFICIENT_YEAR_EVIDENCE preservados                                                                                                     |
| Spec                      | Bloqueado                                | sem MY comprovado nos8 MMVs;XLS V6 produto1236 tem MY2027,mas DEPENDENCY_OR_REVIEW_BLOCKED e fonte PENDING. PDF RangerXL nao se aplica a XLS V6 por extrapolacao                                                          |
| Price                     | Bloqueado                                | MY/identidade/revisoes proprias;produto1236 DEPENDENCY_OR_REVIEW_BLOCKED.7 valoresBRL observados nao sao7 NEW_PRICE nem precos publicados                                                                                 |

Jobs MY reaproveitados: c5b1695a-964d-4fc1-9392-062a2865a98c (ChassiMT,
dc70dc0607478b78f6d926193dd71fb4), d769e7de-627b-412d-80e3-fd75c7732e5b
(ChassiAT,3a859ecd98d995fe666da15332ee109e),b562de2c-5382-4741-8baf-2e0356eaf5db
(Raptor,14ca82e92b7ff95c5930c93c2d4b5e1c).Fingerprint atual igual ao anterior.

A marca esteve ON/unpaused apenas durante as passagens. Ford OFF e pausa final
nao explicam retroativamente a falha HTML. MMV/Spec/Price OFF explicam a ausencia
de despacho desses agentes no piloto, mas nao substituem as dependencias reais.
GateOFF e ausencia de contrato pago nao bloqueiam o transporte deterministico.
UNKNOWN Price nao foi usado como pausa global de trabalhos independentes.

Falhas efetivas corrigidas: RegExp interna; perda de causa/recibos; admissao
financeira aplicada ao ramo Brand sem modelo; resultadoNULL ambiguo; rotas
oficiais/barra final/configurador nao reconhecidos e cadeia de redirects curta.
Evidencia conhecida, revisao pendente e OFF explicito permanecem estados distintos.

## Resultado final verificavel

Jobcdbdf3d1... COMPLETED17:01:17 BRT. Finding novo17a1925e-1764-452a-8c06-885ba53ade97
CONNECTOR_DRIFT: proposta com24 fontes,14 MODEL_PAGE,5 CONFIGURATOR,3 PDF,
1 MODEL_INDEX e1 OTHER_OFFICIAL. Fingerprint proposto ef9791316acfb22e78d5df0956a518691b8029809074df850126cbbf82e4c6b4.
Conector ativo continua8 fontes com fingerprint3435c83344e09eaf877560e37594de098ef1278fc2c5eafcbe5a6726b0769dac.
Nao houve aprovacao, ativacao automatica ou novo spec/preco canonico.

Total desta continuidade:3 novos jobs concluidos (1 SOURCE_MONITOR e2 Brand),
2 findings distintos,0 novos MMV/MY/Spec/Price. Catalogo manteve363 produtos,
20 MMVs e8 vinculosMY; nenhum produto/MMV/MY teve escrita nova na janela.
Revisoes humanas novas:0. Os dois findings sao propostas do fluxo existente;
nao se afirma que exista novo agent_review_case materializado, pois a consulta
por source_ref nao retornou casos para eles.

Reavaliacao final FIPE/MY autorizada com GateOFF nao gerou trabalho duplicado.
Encerramento confirmado revision164:DISABLED,paused=true,GateOFF,FordOFF,
oito switches globais restaurados,0 jobs abertos. Limites10/mes,1/dia,
0.50/agente/dia,1slot global e1 por marca mantidos.

Zero chamadas de inferencia e zero novas reservas/eventos de uso.63 reservas
com hash inalterado5ab2ac3e6b8337ebaac61dbe006121b5;as tres UNKNOWN Price
continuamUS$0.009131. O contador de decisoes de Gate cresceu28->30 somente
por dois recibos DEPLOYMENT_WORKER/OFF,jobnull;nao sao envios OpenAI.
Custo estimado e confirmado de inferencia nova:US$0,por caminho sem provedor.
Custos de infraestrutura/rede nao sao inferidos nem contabilizados como OpenAI.

Regressao final:60 testes focados/10 arquivos passaram;typecheck9pacotes e
build passaram;gate remoto manteve testes Price/Spec/MY/financeiros anteriores.
Lint dos modulos/testes alterados passou. Gates globais lint/test/format foram
executados e falharam em divida de codigo nao alterado;nao sao gates verdes.
PostgreSQL17 isolado e QA rollback/service_role passaram;advisors criticos sem
issues,checks security/performance/health completos. Legacy diff vazio.

Bloqueios restantes:MY nao demonstrado,5 mapeamentosFIPE,revisoes do produto1236,
novo conector ainda proposto e descobertaMMV paga sem contrato aplicavel.
Treze paginas foram verificadas;onze configuradores descobertos,8 verificados
porHTTP,nenhum equipamento de versao validado por essa verificacao.1 request
HTTP falhou no crawl,sem recibo individual no expansor legado para atribuir causa;
0 folhas de produto falharam. Nao transformar isso em especulacao de bloqueio.
Warnings herdados da pesquisa original permanecem historicos;usar o objeto
sourceCrawlTelemetry deste run para os numeros atuais.

Nenhuma nova pagina,fila,agente ou mecanismo financeiro. Producao e Legacy intocados.
