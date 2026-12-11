# Sprint 28B — Reconciliação global do orçamento legado

QA shfsjyjxmgwnlexmdkcs. Corte operacional 2026-12-09 13:38:56.601036 UTC. Inventário de 29 chaves e 60 reservas, com zero PENDING, 12 UNKNOWN e 48 reconciliadas. Todas as reservas do snapshot antecedem o corte. Exposição UNKNOWN de US$ 18,440742. O inventário JSON acompanha datas, referências e vínculos existentes. A disponibilidade da tabela é a capacidade por chave antes dos limites operacionais e do gate.

| Chave | Teto USD | Acumulado USD | PENDING/UNKNOWN/COMPLETED | Saldo legado USD | Saldo por chave pós-corte USD |
| --- | ---: | ---: | ---: | ---: | ---: |
| qa:BR:BAIC:BRAND_CONNECTOR | 2.000000 | 0.035887 | 0/0/1 | 1.964113 | 2.000000 |
| qa:BR:BAIC:MMV_DISCOVERY | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:BAIC:PRICE_INTELLIGENCE | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:BAIC:PRODUCT_YEAR | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:BAIC:SPEC_INTELLIGENCE | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:BYD:PRODUCT_YEAR | 0.400000 | 0.213310 | 0/1/1 | 0.186690 | 0.400000 |
| qa:BR:FORD:BRAND_CONNECTOR | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:FORD:MMV_DISCOVERY | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:FORD:SPEC_INTELLIGENCE | 2.000000 | 0.110769 | 0/0/7 | 1.889231 | 2.000000 |
| qa:BR:GWM:BRAND_CONNECTOR | 2.000000 | 2.000000 | 0/1/4 | 0.000000 | 2.000000 |
| qa:BR:GWM:MMV_DISCOVERY | 2.000000 | 0.769505 | 0/0/6 | 1.230495 | 2.000000 |
| qa:BR:GWM:PRICE_INTELLIGENCE | 2.000000 | 0.141594 | 0/0/4 | 1.858406 | 2.000000 |
| qa:BR:GWM:PRODUCT_YEAR | 4.000000 | 2.373137 | 0/2/4 | 1.626863 | 4.000000 |
| qa:BR:HONDA:BRAND_CONNECTOR | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:JEEP:BRAND_CONNECTOR | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:JEEP:MMV_DISCOVERY | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:JEEP:SPEC_INTELLIGENCE | 2.000000 | 0.026389 | 0/0/3 | 1.973611 | 2.000000 |
| qa:BR:KIA:PRICE_INTELLIGENCE | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:LEAPMOTOR:BRAND_CONNECTOR | 2.000000 | 0.038071 | 0/0/1 | 1.961929 | 2.000000 |
| qa:BR:LEAPMOTOR:MMV_DISCOVERY | 2.000000 | 0.559092 | 0/0/3 | 1.440908 | 2.000000 |
| qa:BR:LEAPMOTOR:PRICE_INTELLIGENCE | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:LEAPMOTOR:PRODUCT_YEAR | 2.000000 | 0.013079 | 0/0/1 | 1.986921 | 2.000000 |
| qa:BR:LEAPMOTOR:SPEC_INTELLIGENCE | 2.000000 | 0.135625 | 0/0/9 | 1.864375 | 2.000000 |
| qa:BR:MG:BRAND_CONNECTOR | 2.000000 | 2.000000 | 0/1/0 | 0.000000 | 2.000000 |
| qa:BR:RENAULT:BRAND_CONNECTOR | 2.000000 | 0.026530 | 0/0/1 | 1.973470 | 2.000000 |
| qa:BR:RENAULT:MMV_DISCOVERY | 2.000000 | 0.481768 | 0/0/1 | 1.518232 | 2.000000 |
| qa:BR:RENAULT:PRICE_INTELLIGENCE | 2.000000 | 0.000000 | 0/0/1 | 2.000000 | 2.000000 |
| qa:BR:RENAULT:PRODUCT_YEAR | 2.000000 | 0.000000 | 0/0/0 | 2.000000 | 2.000000 |
| qa:BR:TOYOTA:PRODUCT_YEAR | 0.400000 | 0.212881 | 0/1/1 | 0.187119 | 0.400000 |

O predicado de capacidade por chave usa o marco zero e o mês UTC. Exposição não conciliada após o corte continua comprometendo a capacidade. Custos confirmados, inclusive overage atribuível, são contabilizados uma vez por reserva. O contador acumulado continua sustentando a reconciliação, e o snapshot conserva as reservas antigas e identifica o timestamp do corte. A restrição por teto permanece intacta para chaves fora do namespace QA. Os tetos persistidos e o ledger são preservados.

O RPC compartilhado mantém o lock da política, seguido do job e da chave, e os limites e slots da revisão vigente. Após o marco zero, os RPCs antigos sem política rejeitam reservas QA e a entrada Price anterior é fechada. O helper interno perde acesso direto por service_role. A permissão Price vigente usa o mesmo cálculo de chave. O RPC e o transporte do Global AI Gate continuam exigindo suas permissões existentes.

Brand, MMV, MY, Price e Spec têm caminhos no worker que podem usar a admissão compartilhada. NG e Watcher AI têm gate de transporte, com adaptação financeira ainda pendente. O runner Batch Research também tem gate de transporte, sem contrato de reserva por Agent Job constatado. Media Enrichment não teve caminho pago com admissão compartilhada demonstrado. Nenhuma chave foi criada para esses caminhos. As chaves configuradas e as regras de autorização de transportes permanecem necessárias. FIPE não usa esse ledger no caminho determinístico.

A migration foi testada com rollback em QA. Os testes cobrem as oito chaves totalmente bloqueadas, grants, gate fechado, reserva nova junto de UNKNOWN histórico, repetição, rejeição de reserva direta e reconciliação posterior. Uma nova sessão verificou revisão 31 DISABLED e pausada, gate pago OFF, zero jobs abertos, 60 reservas e ausência do RPC candidato.

Em PostgreSQL local, três conexões concorrentes confirmaram o limite global e a proteção contra duplicação com o marco zero presente.

## Preflight operacional renovado

Candidato 20261211220000 com SHA-256 34a1d1b15da56fd4d09658786750314160839f5494b82288eac71473eca3222d. O histórico QA contém os contratos de Budget Control, gate, marco zero, planner e controles individuais. O ensaio com rollback do arquivo exato confirmou a capacidade das oito chaves bloqueadas, recusou a admissão com o gate fechado e testou a reconciliação e a repetição. Revisão 31 DISABLED, pausada, sem PENDING ou jobs abertos. Instalação permanente condicionada à autorização operacional.

Price identificou propostas elegíveis para os produtos 1234 e 1233, ambas com PRICE_COMPACT_PERMIT_REQUIRED. O preflight local associa o hash congelado à identidade e à versão de evidência observada. Essa associação ainda carece de vínculo transacional no Agent Job. O contrato implantado concede permissão a um job, e o Worker inicia o fluxo por marca. Nenhuma contagem oficial, reserva ou geração foi enviada.

## Instalação operacional em QA

Arquivo autorizado 20261211220000, SHA-256 34a1d1b15da56fd4d09658786750314160839f5494b82288eac71473eca3222d. O Supabase registrou qa_s28_legacy_budget_reconciliation em 20261211205506. O postflight em nova sessão confirmou US$ 2 por chave nas oito chaves bloqueadas, 60 reservas no ledger, 12 UNKNOWN com US$ 18,440742, consumo pós-corte zero e revisão 31 DISABLED e pausada. O latch permaneceu desligado.

O candidato local do Worker limita o catálogo Price ao produto, MMV e ano-modelo do corpo congelado. A revisão do job deve corresponder à revisão vigente. O matcher compara os bytes reconstruídos da evidência corrente com os bytes congelados antes da contagem e da reserva. Os testes com transporte simulado cobrem falha por divergência e a ordem contagem, autorização, envio. A emissão de permissões para os dois jobs sob uma revisão comum e o fechamento automático dessa revisão continuam pendentes. Nenhum job Price foi disparado.

## Decisão de arquitetura do lote compacto

O perfil de lote na revisão existente reutiliza o lock do Budget Control, Agent Jobs, a tabela de permissões Price e o loop de claim usado pelo FIPE. O Worker reconfirma o recibo do planner e a política. O gate verifica separadamente o hash da contagem e o hash da geração. O fechamento automático mantém os limites e switches e desliga o latch. Um envio autorizado seguido de falha fecha o lote e preserva a reserva para conciliação.

A página oficial Kia contém o valor sugerido riscado e o promocional ao lado. A validação determinística por versão e MY extraiu R$ 194.990,00 para EX e R$ 219.990,00 para SX Prestige. Os valores promocionais permanecem candidatos separados. A aprovação congela o corpo e o hash junto ao recibo de evidência do planner.


## Resultado operacional do primeiro lote Price

O Supabase QA registrou qa_s28b_price_batch como 20261211211612, SHA-256 41297583e5ad271bbed404b11b979edfbe0a9804b42ee99159183eba69b3cb93. O Worker d16721a71f121479b0bc5f08b09e849d168e3e93 entrou em SUCCESS no deployment e1969d87-62af-4517-8a06-58b87f377929. Seu startup confirmou OFF com zero tentativas. O deploy anterior foi removido antes de abrir o lote.

A distribuição começou na revisão 37 com a aprovação de lote 68ecac79-a680-4320-894e-d897f9b80e63. O produto 1234 foi executado como Agent Job 51b05c0b-4fa3-47d5-9940-563def84dc56. O gate gravou COUNT_ALLOWED e uma geração ALLOWED para o hash congelado do EX. A reserva de US$ 0,003041 ficou UNKNOWN depois de PRICE_AGENT_FAILED. O log da versão entregue não registra o status do provedor. Não há recibo atribuível de uso, run persistido ou finding para o lote. O produto 1233 ficou sem job com SEND_OUTCOME_UNCERTAIN. O Worker fechou o lote na revisão 38, DISABLED e pausada, com latch OFF e sem retry.

Saldo diário global US$ 0,996959, mensal global US$ 9,996959, diário Price US$ 0,496959 e chave Kia Price US$ 1,996959. O postflight confirmou zero jobs abertos ou reservas PENDING e preservou as 12 UNKNOWN pré-corte de US$ 18,440742. Os valores oficiais encontrados na leitura da Kia não alteraram preços canônicos.
