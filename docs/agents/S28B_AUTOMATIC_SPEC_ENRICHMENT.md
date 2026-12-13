# Sprint 28B — MY → Spec com fontes Jeep existentes

## Spec Reconciliation & Full Extraction — resultado real

Worker QA `0da539fb-d633-4b97-80a8-a7e8d0e3bf17`, SUCCESS, commit
`43034738344619e6b9f8f181b91f6d1be704854c`. Startup confirmou Gate OFF e
providerAttempts=0. Nenhuma alteração/republicação da Web neste marco.

| Produto | Finding original | Destino existente | Resultado |
| --- | --- | --- | --- |
| 1240 | Potência272cv /534f4302… | PW_0011 /24 | AUTO_APPLIED |
| 1240 | 9marchas /f5f522b0… | PW_0020 /33 | AUTO_APPLIED |
| 1240 | Teto panorâmico /e00f71a5… | EX_0037 /110; elétrico panorâmico comprovado no PDF | AUTO_APPLIED; sem Spec duplicado |
| 1240 | Tração4x4 /ec15c922… | Não equiparar4x4 a AWD automaticamente | REVIEW_REQUIRED |
| 1241 | Potência176cv /9c93cb4d… | PW_0011 /24 | AUTO_APPLIED |
| 1241 | Rodas19pol. /355bfe3a… | EX_0002 /66 | AUTO_APPLIED |
| 1241 | MHEV /9a4466d2… | PW_0001 /860 | AUTO_APPLIED |
| 1241 | NívelII /6fdd2c73… | Rótulo agregado não equivale a equipamento canônico único | REVIEW_REQUIRED |

Seis resolvidos e aplicados automaticamente; dois permanecem em Revisões.
Findings congelados preservados, sem voto humano fabricado. Recibos no run
referenciam os IDs originais; casos automáticos APPROVED mostram a aplicação
na fila existente. Nenhum novo Spec global ou alias foi criado.

| Produto | Job/run preservado | Observações anteriores→documento | Novas | Specs válidos antes→depois | Pendências finais |
| --- | --- | --- | --- | --- | --- |
| 1240 | 0e1c582a-9721-4823-ac20-4b75e84d24a8 | 4→70 | 66 | 0→42 | 28 |
| 1241 | c2aacddc-fdfb-4256-bc5c-6d95a634bf82 | 4→68 | 64 | 0→43 | 25 |

Total85 associações produto/Spec confirmadas, usando45 Specs existentes.
Dicionário ativo320→320. Catalog Completion atualizado para
PENDING_REVIEW/VERIFIED_RASTER_ALL_PAGE_REGIONS. Leitura1/1páginas por PDF;
não se declara catálogo completo sem inventário aplicável de todos os Specs.

A limitação anterior vinha de apenas quatro campos de versions-data. Os dois
PDFs são raster, sem camada de texto. Renderizados a3x, foram conferidos por
região: tabela técnica, faixa de powertrain, legendas e três colunas de série.
Compostos foram separados; cores e formulários de preço não são Specs técnicos.
JEEP_RASTER_V1 reutiliza esses trechos por hash exato no pipeline de evidência
da Sprint27. É replay dos dois documentos conferidos, não OCR genérico para
bytes inéditos. Documento novo exige nova leitura. A regra aprendida de altura
5948e48b… foi consultada e reproduziu1640/1625mm.

Aplicações reais incluem comprimento4404mm, largura1819mm, entre-eixos2636mm,
porta-malas476/1180L, tanque55L, torque400/270Nm,9/6marchas, altura1640/1625mm
e solo204,4/192mm. HDC e motor2,0L somente no Blackhawk; MHEV e Park Assist
somente na fonte Série S. Não se inferiu cilindrada da Série S, eixo do4x2,
posições dos7airbags, tipo de carregador ou abertura programável do porta-malas.
As53 pendências incluem os dois originais e51 observações novas que exigem
equivalência mais precisa ou criação canônica pelo fluxo autorizado.

### Falha real e recuperação

A primeira execução persistiu70/68observações (130findings novos e8referências
existentes), mas falhou na etapa canônica com42501: lock `FOR UPDATE` em
qa_budget_policy sob service_role. A admissão já tinha sido feita pelo
dispatcher. Removido o lock redundante, sem grant financeiro ou SECURITY DEFINER.
Os testes passaram a executar também sob o papel real do Worker.

Recuperação pelos mesmos dois jobs/runs, sem fetch ou extração repetidos.
Cada job preserva a falha em s28Planner.priorFailures e registra
canonicalRecovery=true. Não houve terceiro job/run raster. Os resultados e
findings recebidos foram preservados antes da aplicação canônica.

Lote inicial32356391… encerrou após as falhas. Lote renovado de recuperação
`9fbf0d31-5a2f-478d-b438-a1ef9a1ad092` concluiu sequencialmente e fechou na
política98 DISABLED/paused=true. Budget/Global AI GateOFF; tetos10/mês,1/dia,
0,50/agente/dia, uma vaga global e por marca preservados. US$0, zero reservas
e usage events novos. Três UNKNOWN Kia preservadas: US$0,009131, sem atribuição
de custo individual. Produção/Legacy intocados.

Validação:17 testes focados, typecheck/build globais, lint/formato dos TS
alterados passaram. Checks globais executados mantêm dívida anterior de
lint/test/formato (8erros de lint;10falhas/1579passagens em core). Rollback SQL
passou nos dois produtos, com hash inválido, idempotência, conflito de valor,
permissões e papel real. Postflight real confirmou85seleções, dois jobs
recuperados, sem reextração ou reclassificação de fonte, lote fechado e pausa.

## Ajuste de produto e resultado real — 12/12/2026

Este marco substitui a exigência de aprovação humana da fonte descrita no
histórico abaixo. A aplicabilidade pertence aos agentes; Revisões recebe apenas
incerteza real. Não há aprovação humana simulada nem alteração de preço.

O Brand Connector Jeep ACTIVE v2 (`c1196893-77b2-4983-8b3c-ca4f5f28dc5f`)
qualifica `jeep.com.br` e a MODEL_PAGE `/compass.html`. Spec confronta o conteúdo
da página 1 de cada PDF, o hash exato, o vínculo oficial versions-data→PDF,
MVS, versão, powertrain, escopo de geração e MY canônicos. O catálogo não tem
um ID separado de geração nesses MMVs: o vínculo é restrito ao MVS/powertrain
e MY2027 comprovados, sem afirmar carryover entre gerações/anos.

Os manifests de conteúdo reutilizam os PDFs raster conferidos visualmente,
com trechos e página presos ao SHA256; não usam nome do arquivo ou confiança
numérica como prova. O fetch real repetido confirmou os mesmos hashes PDF e
técnico. Novos bytes sem conteúdo validado permanecem ambíguos; conflito
comprovado revoga a fonte somente no respectivo escopo.

| Produto | Conteúdo identificador na página 1 | Classificação | Run de auditoria |
| --- | --- | --- | --- |
| 1240 | BLACKHAWK 2.0T FLEX HURRICANE; DADOS TÉCNICOS MODELO 2027; 272 cv; 9 marchas; 4x4 | APPLICABLE / VERIFIED | e02d2b8f-6ae0-1623-9f81-94cf8d69b2d0 |
| 1241 | SÉRIE S MHEV; DADOS TÉCNICOS MODELO 2027; 176 cv; 6 marchas; 4x2 | APPLICABLE / VERIFIED | 07e6907d-11f6-b9ea-5cab-bf559d789a40 |

A classificação está em `applicability_evidence.automaticClassification` e no
run determinístico existente. Os casos históricos foram encerrados como
APPROVED pelo agente, com revisão incrementada; o ledger de decisões humanas
permanece vazio. Nova classificação de bytes/identidade inalterados retorna
REUSED_CLASSIFICATION sem novo run/job. Decisões humanas anteriores são
preservadas. O stage existente passa a classificar na mesma transação.

Foi corrigida também a guarda inicial de `qa_s28b_materialize_work`: faltava
SPEC_INTELLIGENCE entre as exceções do lote determinístico. A aceitação exige
o alvo congelado exato e `qa_s28b_spec_source_entry_valid(...,true)`, sem ampliar
modo, switches, envelope financeiro ou acesso a provedores.

| Produto | Job/run real COMPLETED | Campos extraídos | Resultado da reconciliação |
| --- | --- | --- | --- |
| 1240 | 6c0630d0-4686-4cb8-aee4-32ab9e906e01 | potência 272 cv; 9 marchas; teto solar panorâmico; tração 4x4 | 3 SPEC_AMBIGUOUS + 1 SPEC_NEW |
| 1241 | 2933545d-9cd7-4b27-b268-e87249d4a6f3 | potência 176 cv; rodas 19 polegadas; MHEV; nível II | 3 SPEC_AMBIGUOUS + 1 SPEC_NEW |

Os oito findings são UNMATCHED_SPEC, com rótulo/valor/unidade, candidatos de
catálogo e evidência por versão. Não há alias confirmado aplicável; potência,
marchas e rodas têm candidato mas não mapeamento aprovado. Propulsão tem
múltiplos candidatos; tração não tem correspondência segura. Teto panorâmico
e nível II são propostas novas de catálogo. Essas pendências de reconciliação
não são dúvidas de aplicabilidade do PDF.

Extração parcial pelo JSON oficial, não OCR integral. Specs canônicos válidos
1240: 0→0 e1241: 0→0; quatro propostas pendentes em cada produto. Catalog
Completion atualizado para PENDING_REVIEW/PARTIAL_OFFICIAL_VERSION_FEATURES.

Worker efetivo d55081a6-0997-4ca0-a338-7948d709782f / commit4766ff22, sem
necessidade de redeploy: as correções foram implantadas nas RPCs de QA. Jobs
executados sequencialmente entre 22:11:58 e22:12:14 de12/12/2026 (São Paulo).
Política final89 DISABLED/paused=true, loteaa52096d CLOSED, Budget e GateOFF.
US$0, zero chamadas OpenAI e zero reservas novas. As três reservas Kia UNKNOWN
somam US$0,009131 e permanecem sem custo atribuível. Preços Jeep continuam em
Revisões. Produção/Legacy intocados.

Validação: oito testes focados do handler/fetch, typecheck e build passaram;
lint dos TS alterados passou. Teste SQL rollback antes da aplicação cobriu
conteúdo conhecido/desconhecido, conflito de geração, auditoria idempotente,
fila sequencial, ausência de voto humano/reserva e permissões. Postflight real
passou, inclusive reutilização sem reenvio. Checks globais executados: lint
mantém oito erros anteriores; core tem10 falhas/1579 passagens; format:check
mantém436 arquivos anteriores. Nenhuma dependência ou UX nova foi criada.

## Histórico anterior ao ajuste de produto

Escopo exclusivo QA. Reutiliza Agent Jobs, claim/dispatcher, lote determinístico,
switches, Revisões, Budget Control e Global AI Gate. Nenhuma fila, tabela,
camada financeira ou aprovação por job foi criada.

## Fontes preparadas

| Produto/MY | Fonte aplicável | Validade | Caso de revisão | Run de captura |
| --- | --- | --- | --- | --- |
| 1240 Blackhawk 2027 | blackhawk-hurricane-flex-my27.pdf | f8b573aa-42a9-4536-9dcf-d2e143a4ddc0 | 01362f9e-482e-4844-bbbe-be4efb00c43c | 86653abd-c0bd-4bbd-836e-8cca302db98f |
| 1241 Série S MHEV 2027 | serie-s-mhev-my27.pdf | 6167a481-ee4d-4af0-9dba-20cfa3f5a1ff | 9c1dbcb5-fe0f-4054-bfc5-6016be047978 | 37ba6f4d-dedc-428f-8d66-4d0cd59a0287 |

PDFs oficiais sob https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/.
Hashes preservados: Blackhawk cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c;
Série S 9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970.
Os documentos foram conferidos visualmente no marco anterior; novo fetch
confirmou bytes e identidade. O JSON versions-data da página oficial Compass
vincula cada PDF ao respectivo mvsCode e year=2027. Não há herança entre versões.

Capturas são auditoria de vínculo, não jobs de extração. Os dois casos foram
criados PENDING/WAITING e não recebem aprovação do agente. A decisão legítima
usa a sessão do operador, fingerprint e revisão otimista na página existente
[/admin/agents/spec-source-validity](https://compra-carqa.up.railway.app/admin/agents/spec-source-validity).
O piloto Ford XLS permanece com suas verificações originais. Jeep usa o escopo
existente OEM_HTML_SPECIFIC, válido somente MY2027.

## Extração e execução

Os PDFs são raster. A primeira etapa usa dados técnicos explícitos publicados
no JSON oficial da mesma versão, relacionados à ficha vinculada. Não pretende
ser OCR completo do PDF nem cobertura completa do veículo. Nenhuma OpenAI é
necessária para os campos disponíveis; contador de tokens não se aplica.

Na captura atual, são quatro afirmações por versão:

- Blackhawk: potência272cv, transmissão9marchas, teto solar panorâmico e tração4x4.
- Série S: potência176cv, rodas19polegadas, propulsãoMHEV e tecnologias semiautônomas
  nívelII. O rótulo ADAS não é extrapolado para componentes individuais.

O pacote SPEC_SOURCE_FIRST congela alvo, sourceValidityId, sourceRunId,
pdfSha256, technicalSha256, maximumUsd=0 e maximumProviderCalls=0. O hash técnico
exclui preços, cores e scripts dinâmicos: alteração exclusiva de Price não
invalida Spec. O Worker refaz os fetches oficiais e compara os hashes antes de
extrair e gravar. Fonte alterada falha sem IA ou reserva.

O lote existente admite fontes pendentes apenas para aguardar a decisão real;
não materializa antes de VERIFIED/APPROVED. Rejeição ou alteração encerra o
respectivo escopo sem job. Aprovação aciona o trigger existente, replaneja o MY
afetado e libera somente trabalho elegível do lote autorizado. Concorrência1,
uma vaga por marca e oito switches preservados. Conclusão fecha o lote em pausa.

Cada conclusão preserva bundle no job antes da gravação e registra o diagnóstico.
O classificador existente reconcilia com Specs e aliases aprovados. Não foram
encontrados aliases aprovados aplicáveis aos campos selecionados na preparação;
os valores geram findings UNMATCHED_SPEC para as decisões canônicas existentes.
Nenhum novo alias ou valor é aprovado automaticamente.

Catalog Completion lê agent_spec_coverage, já existente. O Worker atualiza
contagens confirmadas/pendentes e marca cobertura parcial. Antes: zero Specs
válidos nos dois produtos. Uma proposta pendente não conta como Spec válido.
Não há reexecução de documento concluído com o mesmo hash técnico; o scopeKey
existente bloqueia duplicatas. Revisões Spec e Price são isoladas por agente,
sem transformar NEW_PRICE em bloqueio de identidade do Spec.

## Validação e estado operacional

Testes focados cobrem quatro campos por versão, troca de PDF, MY divergente,
trim duplicado, isolamento de Price, HTTP503 sem envio ao provedor, fonte não
aprovada, hash alterado, preservação de bundle e falha de persistência.
Fixtures unitárias não representam decisões humanas reais.

Integração PostgreSQL em rollback, sem decisões de fonte: lote pendente não
gera jobs nem reservas; hash inválido e pausa impedem dispatch. Uma revisão
Price sintética com mmvId não bloqueia Spec. O teste de aprovação SQL sobre
caso real foi rejeitado pela revisão automática e não foi executado, mesmo com
rollback proposto. A aceitação E2E depende da decisão real pela UX.

Preparação: duas fontes vinculadas, zero aprovadas, zero jobs Spec executados,
zero novos findings Spec e zero novas reservas. Os resultados operacionais
serão complementados após aprovação real. Capturas de fonte têm custo0.
Os dois NEW_PRICE Jeep permanecem em Revisões e os três UNKNOWN Kia somam
US$0,009131, sem conciliação por estimativa. EX e SX não foram reenviados.

Ford: aliases CH/Chassi, MT/Mec. e AT/Aut. preservados. FIPE comprova Chassi MT
003520-3/2027 e AT003519-0/2027 separadamente. Raptor003506-8 lista até2026;
nenhum MY2027 é atribuído por extrapolação. Revisões MY existentes continuam
necessárias; nenhuma pesquisa MY/Brand repetida sobre evidência inalterada.

Produção e Legacy intocados. Tetos US$10/mês, US$1/dia global, US$0,50/dia por
agente, uma vaga global e uma por marca. Gate permanece OFF; nenhum caminho
pago ou outro agente é liberado pelo lote Spec determinístico.

## Implantação e lote efetivos

- Worker QA: d55081a6-0997-4ca0-a338-7948d709782f, SUCCESS,
  commit4766ff22f0bd5c5be97e6b614e3a473e81f182a1. Startup comprovou
  GLOBAL_AI_GATE_DENIED/NOT_STARTED e providerAttempts=0.
- Web QA:43f95314-ce4a-4d9f-b522-4b77fef94c05, SUCCESS,
  commit4583b0c7ab5ee94723e2411c239a4ad573d7511b, página existente publicada.
- Lote aa52096d-252a-461b-a1bd-40b7b1b4fc9d, política88: OPEN, modeDISABLED,
  paused=false somente para o escopo determinístico dos dois produtos. Budget
  OFF e Global AI Gate OFF. Não habilita AUTONOMOUS nem outros agentes pagos.
  Aguarda as fontes; encerra em pausa após os dois desfechos terminais.
- Hash congelado1240:d6297b7f130ff8b76fa628280d1995899501e02ec270abe28bd8c7183fac1cb1.
- Hash congelado1241:032a022762a3b3a4be6944ed3e4d2361792e88d0626154bc88b16e2ceb4c11b1.

Postflight real: os dois envelopes são válidos como pendentes e inválidos para
execução enquanto não aprovados. Zero decisões de fonte, jobs ou findings de
extração; Specs válidos1240:0→0 e1241:0→0. Isso é um bloqueio humano legítimo,
não um resultado de extração concluída. Os quatro campos por versão descritos
acima são capacidade comprovada em preflight/fixtures, ainda não findings reais.

39 testes focados do Worker e dois do adapter da UX passaram. Typecheck global
e build passaram; lint global mantém oito erros anteriores de core; testes
globais,10 falhas/1579 passagens em core; format:check,436 arquivos anteriores.
Lint dos arquivos alterados passou. Integrações read-only/rollback passaram:
fonte pendente, hash, pausa, isolamento de Price e papel real service_role. As
RPCs novas de leitura/execução não são executáveis por anon/authenticated.
Os advisors mantêm alertas anteriores do projeto; nenhuma tabela/política RLS
ou exposição pública foi acrescentada.

Saldo conservador oficial:US$0,990869 global/dia,US$9,990869/mês eUS$0,50 por
agente Spec/dia. Nenhuma reserva foi liberada para chegar a esses valores.
Próximo evento necessário: decisão real nos dois casos de fonte, já preparada
na UX. Não é necessária autorização individual de job.

Na branch da UX, typecheck/build e os dois testes do adapter também passaram.
Os checks globais dessa branch anterior de QA continuam não verdes: nove
falhas de teste em sete arquivos de core e247 arquivos fora de formato; o lint
global também falhou. Nenhum arquivo protegido ou não relacionado foi corrigido
para ocultar essa dívida. Ambas as worktrees foram revisadas e publicadas.
