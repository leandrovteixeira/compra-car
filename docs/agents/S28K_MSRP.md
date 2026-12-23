# Sprint 28K · MSRP no QA · 23/12/2026

A prova do painel exigia uma data inicial declarada. A BAIC indica somente a data final e a condição de lote. A função qa_s28h_price_review_evidence verifica a observação, o run, o veículo no snapshot, a origem e a identidade canônica. Para o painel por versão sem MY explícito, exige que exista um único produto ativo compatível. A decisão autenticada recalcula a prova no banco e registra no snapshot a data da fabricante separada do início efetivo. O início atribuído usa o dia da primeira observação correspondente em São Paulo.

| Produto | MSRP | Início declarado | Efetivo | Fim informado |
| --- | ---: | --- | --- | --- |
| [T1 PRO 1296](s28k-price-1296.png) | R$ 129.900 | ausente | 23/12/2026 | 31/12/2026 |
| [T1 MAX 1297](s28k-price-1297.png) | R$ 139.900 | ausente | 23/12/2026 | 31/12/2026 |

Os dois registros têm verified e valid_now verdadeiros. O PRO também depende da disponibilidade do primeiro lote de 600 unidades. Essa condição permanece visível e precisa ser conferida pelo operador. A primeira observação ocorreu em 23/12 às 15h47 em São Paulo. O Niro EX e o SX preservaram 04/12.

As imagens mostram o componente AgentReviewInbox renderizado localmente com os dados de QA, o CSS do build, a linha expandida e as ações de servidor simuladas. A asserção confirmou os botões ACCEPT sem disabled. A rota protegida de QA redirecionou ao login. A confirmação em sessão autenticada e a publicação real continuam pendentes. Não houve submissão. Em Revisões, filtre por BAIC e Preços, abra cada versão, confira a [fonte](https://www.baicauto.com.br/veiculos/arcfox-t1) e as condições e use Aprovar e publicar preço se ainda aplicáveis. Os produtos estão privados. A publicação do MSRP e a visibilidade do produto são decisões independentes.

## Resolução e consumidores

A view de períodos antes calculava o término apenas pela próxima publicação. Agora limita o período pela menor data entre o fim registrado e a véspera do sucessor. Um sucessor publicado e depois retirado também impede que o antecessor volte. Um rascunho rejeitado sem publicação não substitui a referência. A função qa_s28k_msrp_status usa o calendário de São Paulo na consulta. A view vw_current_product_public_prices retorna CURRENT ou LAST_KNOWN e o adaptador mapeia a ausência de linha para UNAVAILABLE. Ofertas continuam sujeitas à própria vigência. O histórico de preços foi preservado.

No QA foram encontrados 262 vigentes, uma referência histórica e oito preços antigos bloqueados por sucessores retirados. O produto público 1177 mantém R$ 189.990, fim em 31/10/2026, inclusive em vw_product_value_current_v2. A origem e a observação não estão disponíveis nesse registro histórico. Dez findings hybrid pendentes sem observação correspondente não passaram na prova. O contrato transporta fonte e observação quando disponíveis. Consultas de catálogo, comparação, administração, Flight Control e Price Agent distinguem referência e vigência. Sem teste autenticado de ponta a ponta das telas e exportações.

O ciclo determinístico mantém REFRESH_REQUIRED para a referência expirada. Uma nova captura elegível de igual valor registra somente a observação. O teste SQL usa cópias temporárias, sem jobs ou votos. As datas de 30/12, 04/01 e 10/01 verificam vigência, histórico e substituição hipotética. Duas tentativas da mesma observação produziram uma linha. Veja [regressão](../../supabase/tests/s28k_msrp_reference.sql).

## Entrega

- Migration 20261223192653_qa_s28k_msrp_reference no Supabase QA.
- Web 001fb9cb, Railway QA 0792bdf5-1909-4bc1-a5ee-f5feefd34f9a. Worker mantido, execução financeira e horários inalterados. Revisão 694, SUPERVISED, quatro marcas, quatro ciclos por dia e 16 reservas UNKNOWN.
- Typecheck e build passaram. Testes focados passaram em web (68), adaptador (8) e core (17). A suíte global falhou em oito testes do core. Lint parou em mmv-generation-integration.test.ts e format:check reportou 852 arquivos.
- Após a decisão, verificar uma publicação por finding em product_public_prices, o operador em agent_reviews, as duas datas no source_snapshot e a referência em vw_current_product_public_prices. Confirmar o catálogo público somente se o produto estiver autorizado para exibição.
