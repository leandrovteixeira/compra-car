# Sprint 28B — MY → Spec com fontes Jeep existentes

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
