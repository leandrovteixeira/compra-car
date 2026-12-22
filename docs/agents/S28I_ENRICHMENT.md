# Sprint 28I · QA · 22/12/2026

## Atualização financeira · revisão 665

O Gate já estava ligado no Budget Control. A revisão 645 registrou a autorização. Edições de marca substituíram o objeto de auditoria até a revisão 657. O worker exigia o campo aiGate que faltava nesse objeto. A edição de marca agora lê o Gate sob a mesma trava da admissão e inclui o estado no recibo. A migração anexou uma revisão técnica com a titularidade da política anterior. As revisões históricas foram mantidas.

Em Flight Control, use Orçamento para definir o teto por job, o limite diário por agente e os tetos globais. Salvar atualiza MMV, Spec e Price juntos. A configuração de agentes e marcas continua independente. A autorização do Gate é necessária, e o modo pago permanece SUPERVISED. Cada job recebe uma estimativa por tamanho da requisição e saída máxima conforme o modelo. O limite de entrada é 8192 e o de saída é 800. Os três agentes compartilham o teto de US$ 0,10 por job, US$ 0,10 por agente por dia, US$ 0,10 global por dia, US$ 10 por mês e uma vaga global.

O planejamento pago e a consulta do Orçamento usam a mesma função de pré-admissão para Spec e Price. A revisão precisa do ciclo horário correspondente. WAIT_HOURLY_PASS indica essa espera. A consulta não reserva dinheiro. A cada avaliação os bloqueios temporários são recalculados. O ciclo da 28H, o Gate de envio e o mecanismo de liquidação permanecem os mesmos.

Na varredura direta dos 39 produtos ativos das três marcas ligadas, nenhum candidato satisfez os critérios de inferência. Só os dois Niro tinham painel de versão compatível. O configurador dos Nivus 1220 a 1223 apresentou as versões sem preço e sem ano-modelo. A homologação paga de ambos os agentes segue pendente. Não houve novas reservas, tokens ou custos. A exposição diária anterior de US$ 0,011152 já inclui US$ 0,009131 de Price. O contador da UX considera o período após o marco financeiro. O histórico completo tem 16 UNKNOWN.

A regressão em supabase/tests/s28i_flight_finance.sql testa ON e OFF pelo RPC de política, edições de marca, limites positivos e zerados, vaga, switches e repetição do fechamento de dois jobs históricos do MMV com reserva liquidada e UNKNOWN. A transação é revertida. Os testes da Web passaram em 13 cenários e os do worker em 39. Na árvore Web, typecheck e build passaram. A regressão global teve sete falhas no core, um erro de lint em mmv-generation-integration.test.ts e 854 arquivos apontados pelo formatador.

## Decisão e limites do primeiro piloto

O worker mantém a fila e o ciclo horário existentes. O Source Monitor já armazenava a [ficha oficial](https://www.kia.com.br/niro/especificacoes), mas ela não contém os objetos de versão necessários ao leitor de painéis. A extração cruza o código no painel do produto 2026/2027 com as colunas N.855 e N.861 e os identificadores completos na ficha. A conferência usou também a [matriz oficial, páginas 3 e 4](https://kiasiteblob.kia.com.br/site/Itens%20de%20S%C3%A9rie/itens-de-serie-niro.pdf#page=3). Somente a captura HTML sustenta as gravações. A regra de matriz é específica do Niro. Omissão e traço não viram ausência canônica. Divergências ficam pendentes.

| Etapa | Adaptador e credencial | Decisão |
| --- | --- | --- |
| Brand | Pesquisa OpenAI, chave Brand | Reutilizar conectores ativos e capturas. Pesquisa de descoberta fora do novo disparo pago. |
| MMV | Reconciliação, chave MMV | Manter Flight para conflito real de identidade. |
| FIPE | Consulta determinística, sem chave OpenAI | Preservar vínculos confirmados e decisões humanas. |
| MY | Lookup OpenAI, chave Model Year | Priorizar histórico e anos confirmados. Nenhuma pesquisa paga nova. |
| Spec | PDF e matriz, chave Spec | Reusar ficha e painel. Flight pode sugerir código binário para trecho explícito ainda ambíguo. |
| Price | Reconciliação, chave Price | Priorizar preço vigente. Flight pode conferir uma referência indireta a MSRP com valor único e datas válidas na ausência de preço vigente e de finding anterior. |

Os executores antigos de pesquisa, benchmarks e pilotos não equivalem à admissão Flight. O Gate QA exige autorização vinculada ao job. O piloto GWM isolado perdeu o fallback de chave genérica. Nenhuma nova rota autônoma foi habilitada para esses scripts.

O ciclo em SUPERVISED verifica marca, agente, janela, revisão, identidade e limites. O escopo pago identifica etapa, produto, versão e trecho. O hash vincula o corpo exato, incluindo opções. O worker exige gpt-4.1-mini-2025-04-14 com teto de 8192 tokens de entrada estimados conservadoramente e 800 de saída. A reserva usa a tarifa do MMV. O envio exige autorização, saldo e vaga, com nova validação da evidência. Um envio permitido impede repetição para o mesmo escopo. O checkpoint e a liquidação podem ser repetidos sem reenviar. Uso confirmado liquida inclusive resposta inutilizável. Incerteza após envio mantém a reserva protegida. Apenas opções verificadas podem virar propostas na revisão existente. A IA não publica valores.

## Piloto

Captura `5f4660ba-7d54-4541-be77-b8e812861558`. Duas versões do leitor provocaram reavaliações únicas pelo worker. Os quatro jobs terminaram com cobertura parcial.

| Produto | Jobs de ficha e capacidades | Specs | MSRP vigente |
| --- | --- | --- | --- |
| EX 1234 | 65fc1257-0db8-41f3-b15d-ad5dafa3d5f6 e a1015045-fedb-4b2d-b491-728fac122dee | 21 + 59 + 6 = 86 | R$ 194.990,00 |
| SX Prestige 1233 | 15f824d1-0020-4718-a92d-a21e73782bc7 e ee66f7c7-31d0-4eed-8168-a81ceab9a929 | 21 + 65 + 6 = 92 | R$ 219.990,00 |

Ambos preservaram dois findings e vigência de 04/12/2026 a 04/01/2027. A repetição retornou AWAITING_SOURCE. Altura livre do solo e outros atributos não comprovados continuam sem valor. A diferença para o catálogo inteiro inclui itens não aplicáveis.

Política 657 preservada. Kia, Jeep e Volkswagen ON. Gate global ligado, recibo explícito aiGate ausente na revisão atual, limites de Spec e Price zerados. Nenhuma inferência elegível. Zero tokens e US$ 0 adicionais. Permaneceram 65 reservas, 101 eventos e 16 UNKNOWN com exposição de US$ 18,451894.

## Verificação

Worker QA a74ea4b5 no Railway, deploy 28c7c606-cf91-4f7f-9d4a-ab4f9b2a6812. As três migrações foram aplicadas separadamente no Supabase QA. Regressão em supabase/tests/s28i_enrichment.sql com rollback e cópias locais da política. Testes de transporte simulado e orçamento em s28-flight-paid, s28-worker-preflight, agent-openai-credentials e agent-pilot-budget. Os 39 testes passaram, assim como typecheck e build. A suíte global do core teve 10 falhas, lint apontou 8 erros no core e format:check apontou 1128 arquivos. A validação de concorrência cobre o limite de vagas. Não houve corrida real de duas chamadas pagas nem validação ponta a ponta com cobrança de Spec ou Price.
