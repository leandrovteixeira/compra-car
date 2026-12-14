# ADR 28F · Volkswagen Brasil no Flight Control

Atualização de 14/12/2026 · [Confirmação oficial e continuidade](S28F_CONTINUIDADE.md). As nove pendências FIPE registradas abaixo foram resolvidas na execução seguinte.

14/12/2026 · Compra Car QA · [Evidências do piloto](evidence/s28f/qa.json)

## Decisão

Preservamos a marca original dos produtos, conectores e runs. A chave operacional brasileira passa a ser VOLKSWAGEN para ambas as grafias. A identidade ativa e o alias VW confirmado em 05/10 já apontavam para a mesma fabricante, com [evidência legal](https://www.vw.com.br/pt/volkswagen/informacoes-legais.html). O alvo Volkswagen veio de cadastro manual, e VW veio do catálogo. O Flight Control agrupava os nomes literais. A consulta de marcas, os switches, a política e as janelas agora resolvem o mesmo escopo.

A descoberta anterior em modo dry-run produziu correspondências com versões do catálogo sem materializar MMVs. Não havia MMVs BR dessas marcas. Na fila existente, Brand validou o conector ativo e suas sete fontes cadastradas. MMV releu os findings e as evidências já armazenadas. Não houve nova coleta do configurador. A FIPE fez consultas externas reais ao Parallelum.

A reconciliação exige versão exata, candidato único sem revisão pendente, evidência do fabricante, SUV, motorização, câmbio, tração, potência, cilindrada, entre-eixos e anos explícitos do produto. A regra é limitada às combinações verificadas do piloto. Ano, dimensões e conjunto mecânico delimitam a geração sem atribuir um identificador de geração inventado. Consulte as referências da fabricante para [Tera](https://www.vwnews.com.br/news/2428), [Taos](https://www.vwnews.com.br/news/2705) e [Tiguan](https://www.vwnews.com.br/news/2798).

Somente produtos ativos sem vínculo recebem MMV privado. O job registra o finding de origem, a evidência e o vínculo. A confirmação e as alterações de catálogo usam a mesma transação. A chave de escopo inclui o hash do conjunto de evidências de cada etapa. A FIPE continua a trabalhar por MMV. Nenhuma fila, página, tarefa periódica ou controle novo.

## Antes e depois

| Métrica | Antes | Depois |
| --- | ---: | ---: |
| Produtos totais | 41 | 41 |
| Produtos ativos | 16 | 16 |
| MMVs e produtos vinculados | 0 | 9 |
| Specs preenchidos dos ativos | 1.916 | 1.916 |
| Registros de preço público | 115 | 115 |
| Produtos ativos com preço vigente | 7 | 7 |
| Findings totais | 185 | 209 |
| Pendências históricas | 138 | 138 |
| Novas pendências | 0 | 9 |

Os hashes dos produtos, excluindo o vínculo e a data de atualização, dos valores de Specs, dos preços e dos 185 findings anteriores conferem. Há 1.916 pares distintos de produto e equipamento com cadastro de Spec. Isso não certifica vigência documental de cada valor.

## Piloto na revisão 539

Apenas Volkswagen. SUPERVISED, pausa desligada, Gate OFF, um slot. Auto run por evento nos seis agentes, frequência Manual. Watcher e Generation Classifier desligados. O Worker selecionou os jobs sozinho. Onze jobs e onze runs principais, sem sobreposição. Nenhuma nova autorização paga, reserva ou evento de uso. Custo incremental de IA de US$ 0. Não inclui infraestrutura ou tarifa de terceiros.

| Agente | Produto | Job | Run |
| --- | --- | --- | --- |
| BRAND_CONNECTOR | Marca | `6b186a6b-7059-462b-b3d2-19818a5e8710` | `3a04d1a7-046b-456f-a716-017aa85b7727` |
| MMV_DISCOVERY | Marca | `bfe4decb-0212-4a34-bb15-2a0ae5f40f25` | `2cf75e2b-f1c0-4952-8678-f204086923fc` |
| FIPE_DISCOVERY | 1082 | `ae6eca35-775b-473d-83b1-21f98536115c` | `7b70bf7a-291a-49f3-8b89-be36f4053f56` |
| FIPE_DISCOVERY | 1083 | `2b0354a8-58c9-49cd-9448-1e23ad330037` | `fe2eeb0f-f803-4991-86ad-7eb3c9b30370` |
| FIPE_DISCOVERY | 1143 | `1c05abb4-dd2b-4c78-a92d-2e56307c48fb` | `5008d1d4-71c4-4a49-bcfa-648b593e2bc9` |
| FIPE_DISCOVERY | 1222 | `1ff44840-53ee-43d4-a45b-c0a5bd5d914e` | `e67c1537-8784-49ef-901a-58fc9ad70ac2` |
| FIPE_DISCOVERY | 1075 | `535c66a7-0fb6-4a73-93a5-ed99251d005f` | `dbd9a52d-b9b6-40f1-b306-064b3f761979` |
| FIPE_DISCOVERY | 1076 | `67aa848a-8817-4134-b713-aa9de7c2bf94` | `061fb52f-1729-4c8e-8864-345605173ab2` |
| FIPE_DISCOVERY | 1220 | `c17c5aa5-ed96-4f8c-bb8f-629401900027` | `c2cf65e6-4812-4e2b-87cd-d3ed0f57e33e` |
| FIPE_DISCOVERY | 1223 | `e8d23721-e464-4224-b7c2-08dd933a3946` | `88fb91cc-c35d-432f-85fb-13a22a81a097` |
| FIPE_DISCOVERY | 1221 | `64192df9-a914-4762-9813-60e7e440a3d7` | `0af28456-b77c-4075-8771-185748fc8d7d` |

### Produtos reaproveitados

| ID | Modelo e versão oficial | MY do produto | Specs existentes | Preço público atual (R$) | Candidato FIPE pendente |
| --- | --- | ---: | ---: | ---: | --- |
| 1075 | Tera Tera Comfort | 2026 | 104 | 131390.00 | 005555-7 |
| 1076 | Tera Tera High | 2026 | 115 | 144390.00 | 005556-5 |
| 1082 | Taos Comfortline 250 TSI | 2026 | 132 | 199990.00 | 005527-1 |
| 1083 | Taos Highline 250 TSI | 2026 | 137 | 214490.00 | 005528-0 |
| 1143 | Tiguan R-Line 350 TSI | 2026 | 166 | 299990.00 | 005558-1 |
| 1220 | Nivus Sense 200 TSI | 2027 | 105 | — | 005548-4 |
| 1221 | Nivus Comfortline 200 TSI | 2027 | 116 | — | 005525-5 |
| 1222 | Nivus Highline 200 TSI | 2027 | 123 | — | 005526-3 |
| 1223 | Nivus GTS 250 TSI | 2027 | 131 | — | 005553-0 |

Tera manuais 1073 e 1074 e T-Cross 1208 a 1212 permaneceram sem vínculo por identidade ambígua. Os 25 inativos ficaram intactos. Nenhum produto novo. Os nove vínculos dão acesso a 1.129 valores de Specs e cinco preços existentes. Os outros dois preços vigentes são dos Tera manuais, R$ 105.626 e R$ 121.390.

### Limitações e correção

Os nove jobs FIPE fizeram 208 solicitações e observaram 127 cotações, incluindo repetições entre consultas. A regra inicial de correspondência parcial gerou 24 findings distintos. Quinze sugestões divergiam na versão, motor, transmissão ou geração. Após o piloto, uma correção pontual em QA marcou essas quinze como rejeitadas com trilha de auditoria automática, sem revisão humana simulada. O filtro publicado foi testado contra os 24 pares. Não repetimos a coleta com evidências inalteradas.

Cada MMV mantém uma proposta FIPE em revisão. O estado individual FIPE_MAPPING_PENDING impede MY e, por consequência, Spec e Price. Esses três agentes tiveram zero jobs. Nenhuma aplicação de MY, Spec ou preço novo. Não há homologação ponta a ponta dessas etapas. A aprovação FIPE exige decisão no fluxo de Revisões existente.

## Operação e regressão

O Worker do piloto foi 0d4fbb58 no deploy 9810153a-8df8-471b-acfe-c7cab9f1dca5. A versão final d66455ea no deploy 9544cab8-ba53-4915-be92-e27b6000d7cb inclui o filtro restrito. A Web existente lê a RPC atualizada. A revisão 540 restaura a 449 com perfis idênticos, DISABLED, pausa ligada, Gate OFF e fila livre. Permanecem 63 reservas históricas com o mesmo hash, zero pendentes e 100 eventos de uso. Tetos inalterados.

Em transação revertida, desligar Volkswagen bloqueou VW, ligar vw reativou Volkswagen e dois ciclos de claim não criaram jobs. Os 54 testes focados passaram. Typecheck e build passaram. A suíte geral falhou em core com 11 testes na última execução. Lint também falhou em core e format:check apontou 1.119 arquivos.
