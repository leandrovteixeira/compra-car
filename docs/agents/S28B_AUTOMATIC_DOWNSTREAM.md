# Sprint 28B — execução downstream automática

Implementação QA: Price source-first usa o mesmo lote determinístico já empregado
por FIPE/MY, Agent Jobs, claim, switches, pausas e telemetria. Não cria fila,
orquestrador, controle administrativo ou camada financeira.

Para Compass Blackhawk 1240 e Série S 1241, ambos MY2027 aprovados pelo operador,
a pesquisa oficial resolveu identidade, MY e preço sem IA. O corpo congelado é
um pedido operacional PRICE_SOURCE_FIRST, não um pedido Responses. Contém alvo,
preço observado, URL e hash de conteúdo. Seu envelope exige maximumUsd=0 e
maximumProviderCalls=0. Contador oficial de tokens é não aplicável: não haverá
envio ao modelo. Não se cria uma chamada paga para confirmar extração já resolvida.

O Worker restringe o catálogo ao produto congelado e confere preço/identidade e
hash de fonte antes de persistir qualquer finding. Divergência interrompe a
gravação. O bundle é preservado no job; parsing, persistência e replanejamento
permanecem auditáveis. Gate e Budget continuam OFF, pois não existe custo de
provedor; os limites globais não são alterados e UNKNOWN Price é preservado.

O autorizador determinístico existente passa a aceitar entradas Price de custo
zero, revalidadas contra catálogo, revisão, fonte congelada e perfil. Um job por
vez; conclusão provoca reavaliação das dependências e o lote encerra em pausa.
Jobs com reserva UNKNOWN para o mesmo produto são recusados. SX concluído e EX
incerto não pertencem ao lote Compass.

Hashes preparados:

- 1240: d1bbde6f409e640337b90848f33352fea54b423cdfbca360fa8ab0db68b547f9
- 1241: b72551b7ba7577ac00e2f211d7d5d879ac9bd27cc8c31bc2c0545576f90e944b

Fonte comercial oficial: https://www.jeep.com.br/compass.html, dados estruturados
versions-data, com identidade de versão e year=2027. Preços observados no preflight:
R$278.990,00 e R$233.990,00. Ambos foram confirmados pelo Worker e persistidos.

Testes focados validam hash, envelope zero, recusa de uso de provedor e divergência
de preço/identidade/conteúdo. Integração PostgreSQL em rollback comprova dois
escopos sequenciais, Gate OFF, nenhuma reserva e fechamento automático.

## Operação real em QA — 12/12/2026

| Produto | Job original recuperado | Run | Finding NEW_PRICE | Preço |
| --- | --- | --- | --- | --- |
| 1240 | c56a03f2-fa80-4d12-8099-10c0d3cb4c53 | 289f96f2-516b-407d-8c7e-b089f385f129 | 0ac0f7e5-1e64-4be5-aa9c-529c041ab2b0 | R$278.990,00 |
| 1241 | 32357e6f-d49c-414f-a315-da126a5b9d5b | 34df8a06-d091-451b-8abc-770fcbf35cb7 | 5db72bae-9b95-40e3-ac31-ead93869f68a | R$233.990,00 |

Os dois jobs concluíram sequencialmente às 18:16 BRT, com NOT_STARTED/PERSISTED,
bundle recuperável e um finding needs_review cada. Nenhuma aprovação humana foi
simulada. Price: 2 jobs concluídos; FIPE/MY/Spec/Brand/MMV: nenhum novo job neste
lote. Os cinco MY e o SX concluídos anteriormente foram preservados.

Primeira tentativa do lote 09f27064-0e6b-4927-894f-845b7b33863d falhou em SETUP:
a guarda de permit pago rejeitava qualquer frozenPrice, incluindo source-first.
A exceção foi inicialmente normalizada PRICE_UNEXPECTED_ERROR. A guarda agora
valida o envelope source-first antes de exigir permit pago; COST_POLICY_NOT_ACTIVE
também entrou na allowlist de diagnósticos. Teste reproduz a falha da guarda.
Não houve pesquisa, SDK, run, bundle ou reserva nessas falhas. O limite existente
maxAttempts=2 permitiu uma recuperação dos mesmos IDs, com priorFailures intacto.
Não existe retry de falhas após envio ou de trabalhos concluídos.

Worker operacional: deployment f3a86beb-bf33-4544-8faf-401921044cc2,
commit 8c952263290e1a0fec2d69ef04298dfd8960e1df. Postflight de startup comprovou
Gate OFF/providerAttempts=0. Lote de recuperação encerrou automaticamente na
política83, DISABLED/paused, Budget OFF e oito switches preservados.
O replanejamento após cada conclusão ficou no job: Spec sem fonte revisada;
Price bloqueado pela nova revisão pendente, sem duplicação.

Implantação final de consolidação/aliases FIPE: deployment
9e9f4bbb-55ee-4d6c-95d0-83c3c957c0fa, SUCCESS, commit
1b6e01eb0be33b7d0ee007aa6109e7bb16adab03. Os logs operacionais deixam de imprimir
amostras de HTML de diagnósticos de pesquisa; preservam motivo/alvo/fonte.
Nenhum job adicional foi aberto para validar essa publicação.

Custo máximo, estimado e de provedor deste lote: US$0; nenhuma reserva nova.
As três reservas Kia UNKNOWN permanecem US$0,009131, actual_cost_usd null.
Não se atribui cobrança individual ou custo zero às tentativas Kia. A função
oficial qa_s28_window_usage retorna day/month/agent_used=0,009131: capacidade
conservadora US$0,990869/dia, US$9,990869/mês e US$0,490869/Price/dia.
Há reservas históricas fora desse baseline; os três registros Kia não representam
o total histórico de UNKNOWN da plataforma.

Cobertura: 8/20 MMVs ativos com MY (40%), 196 produtos ativos. Neste lote, dois
produtos ganharam proposta de preço; nenhum preço foi publicado sem revisão e
nenhum MY adicional foi aplicado.

## Spec: fontes recuperadas, execução ainda bloqueada

A página oficial já continha sheetDownloadFile para cada versão. As fichas
foram recuperadas por esses links existentes, HTTP200, uma página raster cada.
Renderização e inspeção visual confirmaram cabeçalho da versão e
“DADOS TÉCNICOS MODELO 2027”; não foi usado o nome do arquivo como prova de MY.

- [Blackhawk](https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/blackhawk-hurricane-flex-my27.pdf):
  739683 bytes, SHA256 cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c.
- [Série S](https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/serie-s-mhev-my27.pdf):
  757889 bytes, SHA256 9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970.

O release Stellantis MY2027 também confirma escopo por versão. As fontes antigas
do Spec em QA cobrem produtos1238 Sport e1239 Longitude; não se aplicam por
extrapolação ao Blackhawk ou Série S. Não há documento registrado nem validade
VERIFIED/revisão APPROVED para os dois MMVs. A reavaliação efetiva do contrato
continua SPEC_SOURCE_NOT_APPLICABLE. O staging de validade s27f existente é
restrito ao Ford1236/fusão107 e seu trigger também é Ford específico; não foi
contornado. O próximo passo é intake/revisão das fichas pelos mecanismos Spec
existentes e admissão funcional se houver extração paga. Não foi iniciado Spec.

## Ford: correspondência comprovada, revisão preservada

Consulta pública FIPE de dezembro/2026, sete leituras, nenhuma IA ou gravação:

| MMV canônico | Descrição FIPE | Código | MY observado |
| --- | --- | --- | --- |
| XL 2.0 CH Diesel 4x4 MT | Ranger XL 2.0 4x4 Chassi Mec. | 003520-3 | 2027 Diesel |
| XL 2.0 CH Diesel 4x4 AT | Ranger XL 2.0 4x4 Chassi Aut. | 003519-0 | 2027 Diesel |
| Raptor 3.0 V6 Bi-turbo 4WD AT 2026 | Ranger Raptor 3.0 V6 Bi-Turbo 4WD AUT. | 003506-8 | 2026 Gasolina |

Endpoints: /cars/brands/22/models, e /models/{12034,12033,10891}/years,
mais /models/12034/years/2027-3, /models/12033/years/2027-3 e
/models/10891/years/2026-1, em https://fipe.parallelum.com.br/api/v2.
Raptor não lista2027. Ford Pro traz texto MT2027, mas imagem/título de destino
ainda2026: não resolver AT ou Raptor pela evidência MT.

O matcher de candidatos agora entende CH/Chassi, MT/Mec./Manual e AT/Aut.,
mantendo transmissão, chassi, combustível e motor discriminantes. A mudança
não aprova aliases canônicos ou MY. Os três receipts FIPE efetivos indicam
reviewBlocked=true: findings MY incertos continuam sem decisão do operador.
Nenhum novo MY/Brand/FIPE foi despachado sobre a mesma evidência. A evidência
complementar está documentada para revisão, sem um loop de pesquisas.

## Validação e pendências

- 31 testes focados Price/FIPE passaram em sete arquivos.
- Rollback PostgreSQL: sequência de dois escopos, Gate OFF, zero reservas,
  fechamento; recuperação dos dois IDs originais sem novos jobs/reservas.
- Postflight SQL read-only passou: runs, findings, bundle, auditoria, limites,
  ausência de envio autorizado, reservas Kia e autopausa comprovados.
- Typecheck global e build passaram. Lint global encontrou oito erros existentes
  em core; última execução global,13 falhas em11 arquivos de core (1576 passaram,
  incluindo três timeouts de mapeamento comercial; primeira execução:12 falhas);
  format:check,436 arquivos anteriores fora de formato. Lint dos componentes
  alterados passou; a baseline global permanece PENDENTE, sem limpeza fora do escopo.
- Desenvolvimento local Node24 emite warning de engine22; gates de build do
  Worker QA executam a regressão/typecheck no ambiente implantado.

Produção e Legacy intocados. Nenhuma nova fila, tabela, camada financeira,
aprovação administrativa ou teto foi criado.
