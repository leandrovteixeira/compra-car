# ADR — encadeamento FIPE e MY por evidência existente

## 13/12/2026 — Brand → MMV por prova literal

Estender o dispatcher e a transação canônica existentes para recibos classificados
de fontes na origem oficial já qualificada. Não exigir aceite por URL nem aprovar
CONNECTOR_DRIFT em nome do operador. Aplicação automática exige ator autorizado,
job/run/fingerprint/snapshot e correspondência literal; fica restrita a identidades
inequívocas, sem alteração destrutiva de atributos. O caminho manual é preservado.
Auditoria em agent_runs/job.input e referência real do finding Brand; não há novo
ledger, fila ou tabela. Evidência MY conflitante não é aplicada por extrapolação.
Detalhes e resultado: S28D_BRAND_MMV_CANONICAL_HANDOFF.md.
Prova operacional QA:21 jobs pela fila compartilhada,10 identidades aplicadas,
6 reutilizadas,9 propostas MY,0 inferência/reserva nova. DISABLED/pausa/GateOFF
restaurados. Conflito de conteúdo oficial não pode ser suprimido apenas por
existir uma versão histórica proposta no mesmo modelo; correção de projeção
isolada na base Web, sem mudar decisões ou criar UX paralela.

## Extração raster e reconciliação — 12/12/2026

A extração anterior usava quatro campos de versions-data; não invocava o
pipeline documental. Para os dois PDFs raster existentes, o Worker reutiliza
trechos conferidos por região/página/hash e os contratos de extração e
reconciliação da Sprint27. A leitura cobre tabela técnica, faixa de powertrain,
legendas e três colunas de série, mantendo compostos separados e evidência
literal. O replay é específico dos bytes conhecidos; documento novo exige nova
leitura, sem adivinhar valores ou declarar OCR genérico homologado.

JEEP_RASTER_V1 e seu hash de observações integram o envelope existente de lote.
O scopeKey distingue a nova extração da etapa HTML concluída, sem repetir a
classificação da fonte. Uma revisão de valor/alias não é bloqueio de identidade
ou fonte; a exceção está restrita aos dois produtos. Oito switches, fila e
orçamento continuam determinando admissão e execução.

A transação valida run/job RUNNING autorizado, alvo exato, fonte VERIFIED,
hash/manifest imutáveis, catálogo ativo, tipo, unidade, opção e conflitos.
Somente equipamentos existentes são escritos em product_specs, observações e
seleções existentes. Findings resolvidos têm caso histórico APPROVED por
recibo automático; não há voto de operador. Decisões humanas e valores
conflitantes não são sobrescritos. Limite explícito43 aplicações/run e apenas
produtos1240/1241. Não há tabela, UX, fila ou camada financeira nova.

Uma migração integrada foi inicialmente rejeitada pelo auto-review; a versão
aceita explicita esses limites e usa patches de trechos exatos das funções
existentes, falhando se a base implantada tiver mudado. Preflight SQL confirmou
todos os destinos e rollback testou ambos os produtos, duplicidade, hash,
permissões e conflito de valor antes do lote real.

## Ajuste do PO — aplicabilidade Spec, 12/12/2026

A fonte não exige voto humano por padrão. Brand Connector qualifica origem;
Spec confronta conteúdo e hash do documento com identidade, MVS/powertrain,
escopo de geração e MY. Correspondência comprovada vincula, incompatibilidade
revoga por escopo e incerteza segue para Revisões. Conteúdo raster já verificado
é reutilizado por hash exato com página/trechos e justificativa, nunca por
filename/confiança. Ausência de prova não é classificação positiva.

A decisão automática usa agent_runs e applicability_evidence existentes; não
insere voto de operador no ledger humano. Casos históricos são preservados e
encerrados, sem criar outra UX/fila. Stage e atualização são transacionais;
locks e reutilização evitam decisões concorrentes e trabalho repetido.

O trigger e o lote existentes liberaram os dois Spec sequencialmente após a
classificação. Corrigida a guarda inicial do materializador para incluir apenas
o Spec do alvo/envelope congelado já validado. Não se ampliam modos financeiros
ou tetos. Taxonomia, aliases e aplicação de valores mantêm suas regras canônicas.
Resultado real e limitações em [Spec Jeep](S28B_AUTOMATIC_SPEC_ENRICHMENT.md).

Status: validado operacionalmente até MY em QA, 12/12/2026. Spec/Price aguardam
revisão humana das dependências.

Atualização posterior: o operador aprovou dois MY e o Worker replanejou as
dependências por recibo humano no claim existente. A aplicação canônica chama
a mesma reavaliação; duplicidade é idempotente e bloqueios de MY são isolados
por ano. Não há nova fila, modo ou autorização financeira. Detalhes e limites
da demonstração em [replanejamento por revisão](S28B_REVIEW_DRIVEN_ORCHESTRATION.md).

O ciclo usa Agent Jobs, brandPlanner, oito switches, lotes FIPE existentes,
Global AI Gate, Budget Control e Revisões. Não cria fila ou controle financeiro.

O lote determinístico existente passa a admitir entradas PRODUCT_YEAR, além
de FIPE_DISCOVERY. Mantém escopo congelado, evidência revalidada, uma vaga,
fechamento automático e modo DISABLED para chamadas de IA. Reservas UNKNOWN
Price não são bloqueio global: permanecem no saldo conservador, mas não
impedem trabalho independente sem custo de provedor.

MY reutiliza apenas evidências dos findings que originaram ou confirmaram o
MMV canônico ativo. Exige correspondência de marca, modelo e versão, ano
estruturado e trecho que corrobore identidade/ano. Não extrai MY do nome da
versão. Ausência de prova gera PRODUCT_YEAR_UNCERTAIN; prova gera proposta
NEW_PRODUCT_YEAR. Ambos passam pelas Revisões existentes. Não aplica catálogo.

O Worker salva o bundle no job antes da persistência canônica e usa os mesmos
diagnósticos seguros do transporte compartilhado. Trabalho determinístico
registra envio NOT_STARTED e custo de provedor zero. Após conclusão, reavalia
Spec/Price e grava os motivos no job. Nenhuma dependência é liberada antes da
aprovação/aplicação humana obrigatória do MY.

Brand/MMV continuam preparados no mesmo contrato de propostas do planner e
nos handlers compartilhados; uma proposta não equivale a autorização paga.
MY com pesquisa, Brand, MMV, Spec pago, NG e Watcher AI permanecem bloqueados
sem envelope/admissão correspondente. Isso não é uma exceção financeira do
Price e não depende de liquidar suas reservas UNKNOWN.

O modo AUTONOMOUS não é habilitado implicitamente. Exaustão de limites ou
pausa impede novos despachos; retomada só ocorre no modo e escopo autorizados.
Lotes determinísticos encerram em DISABLED/paused; switches individuais não
são ligados pelo Worker. Repetição da mesma evidência é recusada pela chave
do planner e jobs concluídos não são reexecutados.

Rollback operacional: manter política DISABLED/paused; nenhuma geração paga
é necessária para recuperar um bundle já persistido. A migração altera
funções existentes e acrescenta apenas leitura de evidências e reavaliação de
dependências; não modifica Produção, Legacy ou decisões humanas.

O primeiro lote MY expôs uma permissão ausente na chamada aninhada de
qa_s28_price_batch_job_allowed pela role service_role. Os cinco jobs falharam
em SOURCE_RESEARCH, NOT_STARTED/NOT_PERSISTED, sem reserva ou run. A permissão
de EXECUTE foi concedida apenas à role de servidor, sem SECURITY DEFINER na
leitura e sem acesso público adicional. A reprodução passou a usar a role real.
Uma recuperação usa os mesmos jobs, com a falha anterior copiada para
priorFailures. Só falhas de contexto antes do envio, sem bundle, run, reserva
ou ALLOWED podem usar a segunda tentativa configurada no limite já existente.
Jobs concluídos e falhas após envio não entram nessa recuperação.

Price determinístico passa pelo mesmo lote FIPE/MY existente quando a fonte
oficial resolve identidade/MY/preço. Congela pacote PRICE_SOURCE_FIRST, alvo,
URL/hash e preço, com maximumUsd=0/maximumProviderCalls=0; contador de tokens
é não aplicável. Worker valida pacote e resultado antes da persistência.
Isso evita pagar por identidade já comprovada e mantém Gate/Budget OFF.
O permit pago continua obrigatório para compact-match/openai. A guarda distingue
explicitamente esses modos; falhas SETUP sem run/bundle/reserva/ALLOWED admitem
somente a recuperação pelo limite maxAttempts já existente, no mesmo job e com
priorFailures. Conclusão reavalia dependências, revisão de preço impede repetição,
e o lote fecha em pausa. Não muda a autorização financeira de agentes pagos.

Fontes técnicas descobertas não se tornam VERIFIED automaticamente. Os dois
PDFs Jeep MY2027 são escopados por versão, mas ainda exigem intake/revisão
existentes; fontes Sport/Longitude não são herdadas por Blackhawk/Série S.
Aliases semânticos FIPE só produzem candidatos de revisão e preservam a
distinção de transmissão, combustível, motor e MY. Evidência Raptor2026 não
libera2027; nenhuma revisão humana é substituída por pesquisa técnica.

No marco Spec, a revisão de validade S27F existente aceita o vínculo Jeep por
documento/versão/MY e mantém o piloto Ford. OEM_HTML_SPECIFIC já era um escopo
do contrato; não se cria novo controle. Pacotes source-first de custo zero usam
o lote existente, podem aguardar a decisão de fonte e só materializam após a
aprovação real. O trigger existente replaneja e o claim compartilhado despacha
sequencialmente. Identidade, hash técnico, hash do PDF e escopo são revalidados
no start. A chave técnica independe de preço e evita repetir documentos válidos.

PDF raster não justifica cobrar por dados já disponíveis na versão oficial.
A primeira extração é parcial e determinística; OCR completo não está incluído.
Aliases/valores novos continuam nas regras canônicas de revisão. Cobertura
pendente é registrada no Catalog Completion existente e não conta como valor
válido. Os bloqueios de revisão de uma etapa não contaminam a outra.

## 2026-12-13 - 28D: monitoramento nao equivale a descoberta

SOURCE_MONITOR e o transporte deterministico de observacao Brand. Baselines
ficam em eventos; nao equivalem a findings MMV ou vinculos tecnicos aprovados.
O replay Brand ja existente pode reutilizar pesquisa anterior sem nova IA;
a admissao valida provider e parent COMPLETED da mesma marca/mercado.
Codigos/etapas por fonte ficam no JSON do job e snapshots existentes, sem
nova fila ou tabela. Correcao de RegExp e teste de HTML eliminam falso 599.
Gate OFF e pausa continuam autoridades; evidencias e resultados em
S28D_SOURCE_CHAIN_DIAGNOSIS.md.

A recuperacao publicada em0b59a995 confirmou13 folhas oficiais migradas,
respeitando dominio/HTTPS e ate4 redirects. Proposta nao e ativacao canonica;
MMV existente nao e redescoberto e MY sem evidencia nao e inferido.
Fim da operacao:revision164 DISABLED/pausada,GateOFF,3 jobs novos,2 findings.
