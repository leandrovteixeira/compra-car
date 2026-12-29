# Commercial Source Intelligence — recibo QA

29/12/2026. Escopo exclusivamente QA. Branch `feat/qa-commercial-source-intelligence`.
Worker ativo: commit `f2230139fafe3f6ec693aa7072052aa579ae0f6b`, deployment
`0c661aaa-87c4-49bd-bbb3-ea1d41662d89` (SUCCESS). Web sem alteração neste marco.
O ambiente Railway chamado internamente `production` pertence ao projeto QA
`ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`; não é o projeto Production.

## Causa e mudança

O Source Monitor anterior partia de entradas fixas, favorecia folhas de modelos e
extraía o primeiro main/article. Preços posteriores, campanhas e estado JSON
podiam ficar ausentes. Hash sem conteúdo original recuperável impedia auditoria
completa. Um resultado negativo descrevia snapshots limitados.

A implementação genérica usa o Source Monitor e Worker existentes. Descobre links,
sitemaps e JSON público dentro dos domínios já verificados, captura HTML completo,
JSON-LD, JSON embutido, PDF e, quando necessário, browser Chromium efêmero.
Não há URLs Ora, montantes conhecidos ou regras novas por fabricante no código.
Robots, proibição explícita de automação, redirects, rate limit, limites de bytes,
tempo e páginas são verificados. Browser permite somente GET/HEAD, sem credenciais,
downloads, service workers ou contorno de bloqueios.

Artefatos originais/renderizados ficam comprimidos com hashes, proveniência e
recibos por estratégia. Captura e identidade são separadas; MY exige evidência
literal. A consolidação aguarda todas as capturas do job e prefere MY explícito
para o mesmo preço/identidade. Identidade incerta permanece em revisão.
Publicação continua no serviço canônico existente, com dedupe e transação.

Price tem seu próprio relógio mesmo usando SOURCE_MONITOR como transporte.
Aliases de marca agregam conectores autorizados e deduplicam seeds. Snapshots
comerciais não substituem as entradas semânticas de Spec/MY. Gate, reservas,
UNKNOWN e permits antigos continuam com a política anterior.

## Piloto real pelo Worker

Jobs gerados automaticamente pelo planejador, sem inserção manual de jobs ou
fornecimento de URL/valor de oferta pelo operador. Horários e recibos estão em
`agent_jobs`, `agent_runs` e `qa_commercial_evidence` do QA.

| Marca | Job concluído | Run | Coleta | Novos findings |
| --- | --- | --- | ---: | ---: |
| BAIC | `2ed8bb2a-9116-4762-b295-066e0f934d17` | `87050e93-4f05-46e6-afce-2aea4a0ee036` | 9.099 ms | 0 |
| KIA | `fd5ad882-a1b6-48fb-93dd-6d616a3e0b61` | `115f6e6c-5e8f-446d-9b25-2fc49666f870` | 8.624 ms | 2 |
| GWM | `af283944-9505-4f9c-827e-698c81897aa1` | `3e8e1906-3338-488d-8275-e81bb22b2272` | 10.103 ms | 11 |
| JEEP | `40882008-6614-412e-8586-60a8ea91827e` | `020502ae-c684-4160-9cd3-4880b454462f` | 8.746 ms | 3 |
| VOLKSWAGEN | `9554b351-8f00-42d2-b352-76902babc147` | `e1c8cafb-29e0-4c85-943a-193333c908f6` | 18.617 ms | 0 |

Formatos reais distintos: cards/tabelas de versões BAIC/KIA, páginas de produto
mais condições e PDF GWM, páginas Jeep, JSON público e PDF Volkswagen.
Os recibos distinguem tentativa de estratégia de extração bem-sucedida; presença
de PDF na cobertura não significa que todo PDF contém preço.
Todos concluíram PRICE_CANDIDATE. Novas passagens BAIC/Jeep produziram zero novos
findings, sem republicação. As cinco marcas foram serializadas no slot global 1.

Cada run determinístico registra `financial.decision=ZERO_PROVIDER_NO_RESERVATION_REQUIRED`,
`actualUsd=0`, `policyRevision=696`. Não houve chamada paga nem reserva fictícia.
O caminho pago anterior permanece protegido pelo mesmo Gate e ledger; este piloto
determinístico não precisou dele. Após corrigir o poll houve também execução paga
automática real: job Jeep `e356b01a-ad9d-4ab7-82d6-75b7293f2129`, run
`ea6456e1-bf55-473f-bd9f-4ea5401ebd72`, reserva
`523178ba-4912-466d-a9ed-aa93e901e97d`: máximo USD 0,002609, custo real
USD 0,000254, COMPLETED/PROVIDER_USAGE às 15:15:58Z. Resultado BLOCKED_SOURCE /
INSUFFICIENT_OFFICIAL_EVIDENCE, reviewOnly e published=false. Nenhuma descoberta
foi fabricada. Recibo anterior em [Price Autonomous Chain](PRICE_AUTONOMOUS_CHAIN_RESULTS.md).

### Regressão Ora 5

Descoberta autônoma das [condições comerciais oficiais](https://www.gwmmotors.com.br/pt/saiba-mais/condicoes-comerciais)
e das páginas de produto, com dois registros por versão consolidados:

| Versão | Montante observado | MY literal nas condições | Resultado |
| --- | ---: | --- | --- |
| [BEV58](https://www.gwmmotors.com.br/pt/modelos/ora5) | R$ 169.990,00 | 2027 | produto 1173; finding `86cf5d3e-1619-4ed2-8118-95e1b833133f`, publicação bloqueada |
| [BEV45](https://www.gwmmotors.com.br/pt/modelos/ora5-bev45) | R$ 149.990,00 | 2027 | finding de identidade `7085eecd-7bfd-44b1-a5f5-e6d0bf69f68b`; nenhum produto associado |

BEV45 tem `proposal=null` porque é AMBIGUOUS_MMV; o montante e os termos estão
na evidência comercial/payload, nunca associados indevidamente ao BEV58.
As páginas sem MY mantêm MY nulo. Termos/vigência permanecem na evidência completa.
Nenhum MSRP foi publicado automaticamente.

## Recuperação e desempenho

Os primeiros jobs GWM e Jeep falharam com SQLSTATE 23514: o contrato existente
de agent_evidence limita excerpt a 1.000 caracteres. A correção mantém o conteúdo
integral no artefato, limita o excerpt e registra valor/identidade antes dos termos.
O planejador criou retries automáticos com `retryOfJob`; falhas originais mantidas.
Dois conectores ativos VW/Volkswagen provocavam SQLSTATE 21000; agregação genérica
de aliases corrigiu o caso sem ampliar os domínios permitidos.

Na observação final, o poll repetia o planejador completo após enfileirar trabalho
pago: 10.307 ms medidos, acima do timeout Data API de 8 s. Migração adicional
remove somente essa segunda passagem: o próximo poll usa claim/preflight intactos.
Teste transacional com o mesmo lock: 4.108 ms. Não aumenta timeout nem orçamento.
Após aplicar, logs reais às 15:16–15:17Z mostraram polls entre 4.191 e 4.551 ms,
sem 57014 nessa amostra e com claim/conclusão do job pago acima.
O alerta de saúde Data API 5xx refletiu esses 57014 e exige observação posterior.

## Validação e preservação

- Última rodada focada: 17 testes core, 27 de coletor/Source Monitor/Price envelope
  e 2 adapter, todos aprovados (46). CI do deployment incluiu esses novos arquivos
  e a cadeia anterior de guards financeiros/canônicos, com sucesso.
- Contrato SQL no QA aprovado dentro de BEGIN/ROLLBACK: captura idempotente,
  consolidação, MY explícito, revisão bloqueada e nenhuma publicação/alteração
  canônica. Fixture atual usa candidato sem produto para coexistir com revisões reais.
  Antes da ativação também foi exercitado o registrar canônico com produto 1173.
- Rollback de sete funções testado transacionalmente com comparação exata das
  definições anteriores, incluindo o poll da migração de desempenho.
- Roundtrip de artefato real GWM: gzip, SHA comprimido, SHA original e 396.240 bytes
  conferem; SHA `206067fefc0a4d52f776df32351595812049ee15b138d3d28d5e20a22c088c28`.
- Nenhuma nova função comercial é executável por anon/authenticated; tabelas com
  RLS e acesso de serviço. Sem segredos novos ou alterações em Legacy.
- `pnpm typecheck`: 9/9; `pnpm build`: aprovado após isolar o adapter Node no
  subpath server-only. ESLint e Prettier dos novos módulos aprovados.
- Checagens globais executadas, mas não verdes: lint com 7 erros preexistentes;
  teste amplo com 13 falhas/1.656 aprovados, incluindo falhas anteriores e timeouts
  locais; format:check com 404 arquivos anteriores fora de formato.
  Tentativa local sob sandbox teve spawn EPERM; reexecução autorizada passou.
  Node local 24.18 difere do Node 22 usado no deployment.

Checksums antes 14:48:59Z e depois 15:17:59Z iguais: produtos, MMVs, MY, FIPE,
Specs, preços publicados, arquivo e política (`de17754455b34d9d036713fbc6553e49`).
UNKNOWN permaneceu 16. Flight 696, SUPERVISED, cinco marcas ON/Ford OFF,
4 janelas/dia, USD 0,10/dia, USD 10/mês e slot 1 preservados.

## Arquivos, migrações e rollback

Core: `commercial-source-intelligence.ts`; adapter: `commercial-source-supabase.ts`
em subpath próprio; Worker: coletor, browser controlado e commercial-source-job.
Testes homônimos e contrato SQL; ADR: [arquitetura](COMMERCIAL_SOURCE_INTELLIGENCE_ADR.md).

Migrações QA: `20261229145136_qa_commercial_source_intelligence`,
`20261229145526_qa_commercial_review_receipt_recovery`,
`20261229150321_qa_commercial_price_schedule_isolation` e
`20261229151539_qa_commercial_single_planner_pass`.

Rollback operacional: aguardar ausência de job comercial RUNNING e executar
`scripts/staging/commercial-source-intelligence-rollback.sql`. Restaura definições
anteriores e cancela somente seus jobs QUEUED com auditoria; mantém artefatos,
revisões e histórico. Restaurar primeiro buildCommand e apt packages do
[config sem segredos](commercial-source-rollback-config.json), depois redeploy do
commit anterior `5842b8eb9b82d278ae0400b5f5212f923623177a`; o commit antigo não tem
os novos testes. Não remover tabelas ou histórico financeiro.

## Limites e PENDENTE

Cobertura é limitada, não exaustiva: GWM visitou 16 URLs e deixou 165 pendentes;
Volkswagen deixou 145. Ausência de preço em uma captura nunca prova ausência
global. Headless e PDF têm regressões controladas; não houve necessidade de
browser real para confirmar os dois preços Ora. Não se observou mudança real de
preço da fabricante durante a sessão; mudança de conteúdo/fingerprint é coberta
por testes, e retries reais por mudança de estratégia foram observados.
Não se aguardaram quatro janelas de um dia completo. PENDENTE: acompanhar saúde
Data API após a correção de poll e latência sob carga prolongada. Production e
Legacy não receberam alterações.
