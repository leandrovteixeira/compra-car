# ADR 28F · Confirmação FIPE e continuidade por MMV

14/12/2026 · Compra Car QA · [Comprovantes e logs](evidence/s28f/continuity.json)

## Resultado

As nove propostas pendentes da primeira execução foram confirmadas com consulta individual no [portal oficial da FIPE](https://veiculos.fipe.org.br/), referência dezembro de 2026. Todos os casos têm código confirmado, uma única combinação canônica de ano de produção e MY em estado ACTIVE e zero decisões humanas registradas. Permanecem as 138 pendências históricas fora desses nove casos. Nenhum novo finding.

| Produto | MMV | Produção/MY | Motor, potência, câmbio e combustível | Código FIPE | FIPE R$ | Specs | Preço de tabela publicado R$ |
| --- | --- | --- | --- | --- | ---: | ---: | ---: |
| 1075 | Tera Comfort | 2026/2026 | 1.0 · 170 TSI · 116 cv · AT6 · Flex | 005555-7 | 113.726 | 104 | 131.390 |
| 1076 | Tera High | 2026/2026 | 1.0 · 170 TSI · 116 cv · AT6 · Flex | 005556-5 | 124.644 | 115 | 144.390 |
| 1082 | Taos Comfortline 250 TSI | 2026/2026 | 1.4 · 250 TSI · 150 cv · AT8 · Flex | 005527-1 | 168.395 | 132 | 199.990 |
| 1083 | Taos Highline 250 TSI | 2026/2026 | 1.4 · 250 TSI · 150 cv · AT8 · Flex | 005528-0 | 180.216 | 137 | 214.490 |
| 1143 | Tiguan R-Line 350 TSI | 2026/2026 | 2.0 · 350 TSI · 272 cv · AT8 · Gasolina | 005558-1 | 281.525 | 166 | 299.990 |
| 1220 | Nivus Sense 200 TSI | 2026/2027 | 1.0 · 200 TSI · 128 cv · AT6 · Flex | 005548-4 | 107.274 | 105 | — |
| 1221 | Nivus Comfortline 200 TSI | 2026/2027 | 1.0 · 200 TSI · 128 cv · AT6 · Flex | 005525-5 | 137.113 | 116 | — |
| 1222 | Nivus Highline 200 TSI | 2026/2027 | 1.0 · 200 TSI · 128 cv · AT6 · Flex | 005526-3 | 138.881 | 123 | — |
| 1223 | Nivus GTS 250 TSI | 2026/2027 | 1.4 · 250 TSI · 150 cv · AT6 · Flex | 005553-0 | 159.759 | 131 | — |

## Evidência e decisão

Os nove produtos públicos ativos antecedem esta reconciliação. Os produtos 1075, 1076, 1082, 1083 e 1143 foram registrados em 01/09/2026 e os quatro Nivus em 21/09/2026. A origem verificável de produção e MY é o registro de cada produto. Não há identificação suficiente do importador ou documento original de cadastro. A descoberta histórica de MMV não informava o ano. O portal corroborou o MY de cada produto. O ano de fabricação foi preservado exclusivamente a partir do cadastro.

Os candidatos iniciais da Parallelum apontavam para 2027. Para os cinco produtos 2026 recuperei a cotação histórica de 2026 pelo código e consultei esse mesmo ano na FIPE. Nos nove, código, fabricante, descrição, ano, combustível e valor do mês conferiram. Não existiam mapeamentos ou decisões aceitas para reaproveitar nas tabelas de produto e MMV consultadas. A observação oficial foi obtida no navegador antes da execução do Worker. Os jobs validaram esses comprovantes e gravaram o resultado. Não há integração de coleta automática permanente com o site da FIPE.

O código de motor comercial não equivale à potência em cv. A versão do fabricante, carroceria SUV e motorização vêm das evidências de MMV. Cilindrada, potência, transmissão automática, marchas, entre-eixos e tração foram conferidos nas Specs. Os oito flex têm consumo registrado para gasolina e etanol. O Tiguan a gasolina tem tração integral. A FIPE não explicita todos esses atributos no rótulo. As referências complementares são [Tera](https://www.vwnews.com.br/news/2428), [Taos](https://www.vwnews.com.br/news/2705), [Tiguan](https://www.vwnews.com.br/news/2798), [Nivus](https://www.vw.com.br/pt/configurador.html/__app/nivus.app) e [Nivus GTS](https://www.vwnews.com.br/news/2407).

A regra [20G](MMV_MARKET_RECONCILIATION_20G.md) permite a confirmação por evidência oficial. O procedimento exige candidato único pendente, dependência READY, ausência de conflito ou decisão prévia e igualdade com o comprovante específico. Mantém a proposta secundária original, registra fonte FIPE no vínculo e cria recibo automático na estrutura existente de Revisões sem atribuir revisor humano. As 15 alternativas rejeitadas no piloto anterior só deixam de bloquear quando correspondem ao mesmo MMV com código distinto confirmado.

## Continuidade

O mesmo Worker usa a fila e o scheduler existentes. A chave inclui etapa, MMV e evidência aplicável. Cada confirmação prepara apenas o ano comprovado do respectivo MMV. O job MY confirma o ano com produto ativo, consulta oficial, vínculo e dependência prontos. A pesquisa paga de MY permanece fechada. Os caminhos de reutilização de Spec e Price são independentes entre si e dependem do MY aplicado. Nenhuma FIPE continuou pendente neste conjunto.

Os nove jobs Spec verificaram 1.129 valores já registrados, com os mesmos hashes por produto. Não houve nova extração ou certificação de vigência documental. Os cinco jobs Price verificaram os registros manuais de preço público sugerido na visão vigente. Não houve gravação de preço novo. Os Nivus não tinham oferta, observação ou preço publicado aplicável. O configurador confirmou as versões, sem preço de tabela verificável para o MY. As cotações FIPE ficaram separadas do preço de venda.

Na Volkswagen inteira, mantiveram-se 41 produtos, 16 ativos, nove MMVs, 1.916 valores de Specs, 115 registros de preço e 209 findings. Os hashes anteriores de produtos, Specs, preços e findings conferem. Nenhum processamento de Brand ou MMV foi repetido.

## Operação

A revisão 598 habilitou somente Volkswagen, SUPERVISED, seis agentes por evento, um slot, pausa desligada e Gate OFF. Os 32 jobs reais concluíram sem sobreposição, reserva ou chamada de inferência. Foram 18 aplicações canônicas. A revisão 599 restaurou a 540 com perfis iguais, DISABLED, pausa ligada e fila vazia. As 63 reservas históricas preservaram o hash, zero pendentes, e a contagem de uso permaneceu em 100. US$ 0 de IA incremental. Limites preservados em US$ 10/mês, US$ 1/dia e US$ 0,50/agente/dia.

A migração de QA foi publicada na branch do Worker. A Web e o executável do Worker já consumiam as funções atualizadas. Sem novas telas, agentes, filas ou controles. Nos ensaios com rollback um bloqueio deixou oito alvos prontos, o segundo claim simultâneo foi impedido e duas passagens após a conclusão não repetiram jobs. Os 54 testes focados, typecheck e build passaram. Na suíte geral, lint falhou em core, 12 testes falharam em core e format:check apontou 1.119 arquivos.

## Rastreabilidade

| Produto | MMV ID | Finding FIPE | MY aplicado |
| --- | --- | --- | --- |
| 1075 | `b285dee5-244a-491f-a330-95eb67f0ced7` | `156c0780-5501-41e5-880e-81c7e7f57559` | `041fa909-63ba-42f7-8339-5fbca6f26c59` |
| 1076 | `b5d139dd-a7f7-4441-b957-fcd22eb28d37` | `b0e1e05b-f9ec-4db4-a445-b53ebcac49dc` | `091f2539-3b18-40f7-9792-d6f1a7dd4ce3` |
| 1082 | `4673b3d8-f02c-4619-8d26-86506ff6dd52` | `7949fced-8a95-41dc-8c48-cde61d7c7c35` | `be278b54-0575-4ada-bebd-6ed40eadeac5` |
| 1083 | `6f9e03c2-fe30-4421-85b1-500c7b710624` | `1405f876-8318-4a37-8d29-eaf6ae288643` | `54975fae-211d-4df4-bd17-90a6dd51841f` |
| 1143 | `85a70ae9-8a14-438c-aa9e-3d0e39d21f52` | `735a67c6-fdbd-4c02-813f-d6237bc7f9a7` | `a91e8925-ffa6-44ba-bac4-1abccfb7f5b8` |
| 1220 | `eb4d8989-b144-47d7-88e6-1a22333becf1` | `eba8cea6-62a1-4fae-9cf3-eaa4d5bcebe8` | `b761d22f-063a-4927-98df-c4468e824826` |
| 1221 | `ff0bfca0-6b52-4cdd-a170-d91858712db8` | `44155969-8383-4fbc-afe9-7024865ccf22` | `4ee4c0fd-1f4d-4efc-83e2-2b12dc20615d` |
| 1222 | `a3a9d55c-01f7-4ae4-826c-6f56c7d4804c` | `71c96a03-f2a4-4749-b903-888707ca092f` | `c5815169-1cc7-42f8-9d59-f6fc85cd5c50` |
| 1223 | `fbd6edd9-7f59-4549-a1eb-b1edab623b33` | `7c9460db-5f8a-47b5-89b7-1c6412a4f45e` | `a823d6fe-583b-4c1b-9387-ef0c2b929295` |

| Produto | Etapa | Job | Run |
| --- | --- | --- | --- |
| 1075 | FIPE_DISCOVERY | `55d49b91-37f3-44ca-b4b8-5b6312251136` | `ed92ff8f-3fcf-4195-afda-92e1ebb5773e` |
| 1076 | FIPE_DISCOVERY | `66ee5dc6-233d-445d-bf93-90d1e50bb2c5` | `a9e8455f-0fb6-4dbe-acd6-051b4a153cf0` |
| 1082 | FIPE_DISCOVERY | `c672b5ee-8e6b-4dcf-9c18-fd1001b37923` | `8b3be47a-5d2b-40b7-9865-23bda770d677` |
| 1083 | FIPE_DISCOVERY | `9266d586-c81a-4453-865b-61ffc794964f` | `ed619e2c-81c5-4549-b06b-41b21608340b` |
| 1143 | FIPE_DISCOVERY | `1030c7f1-16fd-42a4-aefc-815a5a7bcc45` | `40ec4244-97fa-44cf-a91b-3b4b09c05008` |
| 1220 | FIPE_DISCOVERY | `b4a38f65-5829-49e2-b6cf-efbe5095a7b2` | `2b4be253-a010-448a-b0b9-0ac4f503df5b` |
| 1221 | FIPE_DISCOVERY | `24b46777-24bd-49a8-b5f4-7e46cf868ad2` | `86c01b14-a6e9-45ff-86aa-b4041c0b48a9` |
| 1222 | FIPE_DISCOVERY | `ca3191ca-9cef-4cd7-8eb7-9606dc5abdfd` | `1830ebbf-dd27-4b8f-bf92-f0d848e277ed` |
| 1223 | FIPE_DISCOVERY | `35bca521-e5a1-441d-a114-39ff47870cff` | `f572adf4-d7d3-434b-a4aa-705e91496ee7` |
| 1075 | PRODUCT_YEAR | `f030a480-f628-4fe9-982b-93e0430e4d5e` | `bbe8c06f-0828-47c4-bdc3-6056391030bd` |
| 1076 | PRODUCT_YEAR | `94b8c2a4-24a1-4404-b20b-39ad4c1ac82f` | `f6a3d813-cd0a-4250-970b-afe5a34bb923` |
| 1082 | PRODUCT_YEAR | `d825fd43-ee82-48f3-a58f-d06af861a4fc` | `306820ff-6ed0-42a0-a47b-0f799f1e2517` |
| 1083 | PRODUCT_YEAR | `312b7f80-c981-4d57-a197-ba1e7dfafed2` | `33aa2c8b-8937-411f-8f44-c5c4fee44ed6` |
| 1143 | PRODUCT_YEAR | `77c478e0-f6b7-4f4a-9b2c-ad6cfbcca910` | `2a56d2ee-95b5-4ad6-9a87-f7200f0109d4` |
| 1220 | PRODUCT_YEAR | `a4535b41-c0f0-4064-9728-efab51361632` | `600d38e8-c639-4c93-925a-68d620ded98f` |
| 1221 | PRODUCT_YEAR | `37a6a3d6-7bf2-4e9f-afda-ff9de1f328cd` | `32963d9a-d377-4a59-a9a5-5288f4b67eed` |
| 1222 | PRODUCT_YEAR | `f9a18842-af8d-4807-95df-2208e7350de6` | `5af1e82e-6e8f-4642-b3de-190a058e5b3f` |
| 1223 | PRODUCT_YEAR | `9e09f570-d1eb-4c11-a75e-efc275219a68` | `0cc56643-d3d5-4691-9e17-1fa7c29cead8` |
| 1075 | SPEC_INTELLIGENCE | `a93c6da6-0f8e-4eab-b33d-558ba0cde29e` | `36377151-a94c-4271-9345-22826f61923a` |
| 1076 | SPEC_INTELLIGENCE | `90d49f9f-4de0-48b5-8b12-38c37eabb084` | `f903757b-7e31-42df-a6e4-4edef1df11ed` |
| 1082 | SPEC_INTELLIGENCE | `7eab3250-f761-46f7-87ec-b1ed1248a61c` | `53342eda-bba1-45d2-a8b6-d9c87cbaf0ec` |
| 1083 | SPEC_INTELLIGENCE | `d353c612-9f77-4afa-880a-94fac1d90d7c` | `f487e5d1-df58-4c14-913b-072d88d541b6` |
| 1143 | SPEC_INTELLIGENCE | `39bfa185-8367-46fa-ba32-6987cb7e73b0` | `7baf161a-a0a0-4a1f-b65b-02593501f134` |
| 1220 | SPEC_INTELLIGENCE | `64e18f3e-c734-47d0-b18e-9c078997a1d6` | `3f128e7f-1a1c-4191-8919-6718b12842a3` |
| 1221 | SPEC_INTELLIGENCE | `58ec48bc-984f-4b60-bbf2-d8566d3a78a1` | `f4e52274-9f74-4b3a-9ea9-9af044874e1f` |
| 1222 | SPEC_INTELLIGENCE | `a8e43fb8-d4f4-4d85-843c-02f85e7b273b` | `3b0f012f-b22e-4fbf-9cef-66b931de4fb0` |
| 1223 | SPEC_INTELLIGENCE | `f7a9444b-6a3d-4357-a285-611e227591e5` | `170649a3-918e-4069-b4fe-bdadefc2440f` |
| 1075 | PRICE_INTELLIGENCE | `b6c8282a-294f-4487-8325-35e56913de21` | `c7f183fc-999a-4f46-ba74-eca3af5d2731` |
| 1076 | PRICE_INTELLIGENCE | `27900501-67c5-49c0-b398-02e4cde3091b` | `43d3f383-c705-4d6f-9ff4-932ac423831f` |
| 1082 | PRICE_INTELLIGENCE | `7fd36fef-dd4e-4f19-ad0a-7f707a4f434c` | `c1aeb8c1-9f1f-439e-997e-43a94e12360d` |
| 1083 | PRICE_INTELLIGENCE | `d2021e88-7660-4631-ad02-82410810a4cd` | `2995e9a3-6a4d-40d1-ae75-99281799b8e9` |
| 1143 | PRICE_INTELLIGENCE | `1bdb7bd0-271c-4ae0-8a01-11e22a01c3f9` | `e1d6552a-f56a-4c91-8222-52722918e55c` |
