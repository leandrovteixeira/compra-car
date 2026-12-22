# Sprint 28J · Brand e Model Year em QA

## Contrato

O worker e o painel usam a revisão 680. A migração copiou o proprietário e os valores da revisão 665 e manteve o Gate ligado, SUPERVISED, uma vaga e Kia, Jeep e Volkswagen ligadas. O teto é US$ 0,10 por dia global, por dia por agente e por job, e US$ 10 por mês. Os limites não são saldos independentes.

| Caminho auditado | Comportamento |
| --- | --- |
| Brand Connector | O CLI usa OPENAI_BRAND_CONNECTOR_API_KEY, pesquisa Web, limite de saída 6000 e métricas de busca e tokens. A expansão HTTP reutiliza pesquisas e domínios conhecidos. |
| Model Year | A chave OPENAI_MODEL_YEAR_API_KEY pertence a MODEL_YEAR. A fila e o Gate usam PRODUCT_YEAR. A pesquisa de lançamento usa busca Web em segundo plano e reporta tokens e buscas. O reaproveitamento de evidência classificada é gratuito. |
| Flight | Os cinco agentes usam o mesmo envio síncrono com gpt-4.1-mini-2025-04-14, entrada estimada em até 8192 tokens e saída de até 800. FIPE segue determinístico. |

Os adaptadores de pesquisa e benchmarks continuam disponíveis nos fluxos antigos, sujeitos ao Gate. Ferramentas de busca e polling desses adaptadores não cabem no contrato financeiro do envio único tarifado. O caminho autônomo interpreta apenas conteúdo oficial já capturado, sem busca paga adicional. O CLI de Brand voltou a produzir relatórios locais de telemetria e diagnóstico de reutilização. Eles não movimentam o ledger.

O planner mantém a avaliação horária e os eventos de fonte. O caminho pago exige conector ativo, captura legível, identidade no escopo, lacuna, switches, janela e reserva. A requisição é revalidada antes do envio e na leitura do resultado. O hash e o escopo impedem outro POST após autorização de envio. Erros de transporte conservam incerteza financeira. Um checkpoint permite repetir a liquidação. As permissões de escrita continuam nas rotinas existentes.

Brand tenta interpretar cartões ambíguos de uma página de modelo sem veículos estruturados. O modelo pode apenas confirmar ou recusar a opção literal. A confirmação passa ao MMV Discovery. MY exige MMV ativo único, FIPE confirmado e evidência de linha ou MY vinculada à versão. Anos existentes, fontes reutilizáveis, conflitos e decisões pendentes são preservados. A proposta de MY segue a revisão NEW_PRODUCT_YEAR. O contrato canônico cria ou reutiliza o produto após decisão válida. Um novo produto ou vínculo permite reavaliar Spec e Price separadamente na mesma hora. Não há aprovação humana simulada.

## BAIC

Antes da preparação não havia identidade canônica ativa, alvo, conector ativo, captura, MMV ou produto BAIC. A busca local por BAIC e Arcfox na tabela de modelos FIPE não encontrou códigos. A proposta histórica d3a4fd4f-fc41-41e7-a121-50041940bfab tem lista de fontes vazia e alerta de domínio agrícola. Ela permanece em revisão.

A marca aparece em Marcas com o alvo 9dd631ae-66d7-4c27-9b5f-a50ee5892af3 desligado. A configuração inicial copia os switches globais. Ao habilitar e confirmar pela UX, o RPC habilita o alvo e instala a configuração oficial inicial somente se não existir versão do conector. O monitor usa [BAIC Brasil](https://www.baicauto.com.br/), [Arcfox T1](https://www.baicauto.com.br/veiculos/arcfox-t1) e [Arcfox T5](https://www.baicauto.com.br/veiculos/arcfox-t5). A matriz de testes confirma T1 PRO, T1 MAX e T5 MAX por títulos literais. Preço exibido não determina MY. Nenhum preço foi publicado. O piloto ao vivo aguarda o operador ligar a marca.

## Resultados

Job Jeep b04b3e33-344a-4af7-8671-3e9d90e7c249 concluído pela expansão determinística. O run 2e2b0bf6-bb2b-47b0-8192-04d100fdbf02 reutilizou a pesquisa anterior, fez nove requisições HTTP sem falhas e retornou 22 URLs sem acréscimos. A proposta CONNECTOR_DRIFT 55441d93-87ec-422f-8a25-254e7a497b45 aguarda revisão. Nenhum vínculo foi substituído.

A varredura encontrou 18 páginas compatíveis da Kia, 13 da Volkswagen e nenhuma página de modelo legível da Jeep. Nenhum candidato pago de Brand ou MY. Nenhum MY ou produto novo aplicado. O catálogo preserva os Niro 1234 e 1233 com 86 e 92 Specs, respectivamente. Zero tokens e dólares incrementais, 65 reservas, 101 eventos e 16 UNKNOWN preservadas. A homologação paga de Brand e MY segue pendente.

Regressão SQL com rollback em supabase/tests/s28j_brand_my_flight.sql e nos dois scripts da 28I. Testes focados de core, worker e Web passaram em 72, 93 e 13 casos respectivamente. Typecheck e build passaram nas duas árvores. Na execução global inicial, core registrou 11 falhas na árvore worker e 9 na Web, lint apontou 8 e 1 erros e format:check apontou 1128 e 854 arquivos. Nenhum teste de provedor simulado comprova faturamento real.
