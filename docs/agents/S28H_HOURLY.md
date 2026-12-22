# 28H · Enriquecimento horário no QA

22/12/2026 · [Recibos de QA](evidence/s28h/qa.json) · [Consulta de conferência](../../scripts/agents/test/s28h-hourly-receipts.sql) · [Regressão](../../scripts/agents/test/s28h-hourly-rollback.sql)

## Decisão e causa

Os dois vínculos foram aceitos em 21/12, às 11h44 de Brasília. O replanejamento após FIPE detectou MY existente. O caminho de Spec exigia uma fonte com validade previamente aprovada. O de Price aguardava um permit de compact-match na EX e uma proposta sem vigência na SX. O checkpoint já incluía a hora, mas mudar de hora não percorria os produtos para reaproveitar os painéis oficiais. Um hash de fonte sem mudança também não produzia novo evento.

O worker de QA chama `claim_next_agent_job`. Antes do retorno por checkpoint, dentro da trava existente, a função chama `qa_s28h_hour`. Um recibo em `qa_s28e_windows.enrichment` por marca identifica a hora UTC já processada. O primeiro poll livre de cada hora percorre as marcas habilitadas, exceto durante pausa e lotes exclusivos. Se o worker estiver parado, a retomada avalia o estado corrente. Não há reprodução de horas perdidas. O Source Monitor conserva suas janelas.

A avaliação verifica MMVs, FIPE, MY ativo, produto e pendências de origem. A descoberta e o handoff de eventos permanecem no planejador anterior. Um vínculo de produto sem identidade confiável continua pendente. O percurso usa o MMV do produto histórico e normaliza VW e Volkswagen. Uma aplicação nova exige correspondência exata do painel com versão, modelo, produção e MY. O painel deve ser único, proveniente do último snapshot bem-sucedido de uma página oficial ativa. A Rio Limited permanece fora da Prestige.

Os trabalhos locais de Spec e Price usam os tipos existentes e passam por QUEUED, RUNNING e COMPLETED em série na mesma transação de claim. Por isso as quatro datas de conclusão usam o mesmo now() transacional. Cada etapa tem subtransação própria. A fila externa não recebe o provedor local `official-panel`. Os helpers são privados. Os switches, o ator ativo, a revisão, a janela e o slot são verificados. Não há cliente OpenAI neste percurso. A rota financeira existente continua responsável por permissões e reservas. Quando falta painel, o fallback consulta a elegibilidade anterior e os limites antes de encaminhar a proposta.

O histórico de jobs evita repetir evidência concluída. Falhas de aplicação local têm espera de uma e duas horas, com suspensão na terceira falha até mudança relevante. Uma lacuna sem prova permanece em espera por fonte ou revisão. O extrator só reconhece as expressões literais mapeadas em `qa_s28h_specs`. Ausência explícita é distinta de omissão. Em conflito, preserva-se o valor anterior e o recibo lista os campos divergentes. A cobertura parcial não declara o veículo completo.

## Prova real

Às 11h00 de Brasília o worker avaliou Kia (2), Jeep (21) e Volkswagen (16). O snapshot da [Kia Brasil](https://www.kia.com.br/niro) foi capturado às 00h00. A execução reaproveitou os MY 2026/2027 e produtos existentes, sem nova aprovação FIPE.

| Produto | FIPE | Specs canônicas | Observações Price | Preços publicados vigentes | MSRP BRL |
| --- | --- | --- | --- | --- | --- |
| 1234 EX | 018099-8 | 0 → 21 | 0 → 1 | 0 → 0 | 194.990 |
| 1233 SX Prestige | 018100-5 | 0 → 21 | 1 → 2 | 0 → 0 | 219.990 |

Foram conferidos 42 registros em product_specs e 42 seleções confirmadas. Exemplos comuns incluem seis velocidades, aro 18, pneus de largura 225 mm e telas de 10,25 polegadas. A EX tem LFA e câmera de ré. A SX tem seletor SBW e tampa elétrica programável. Os códigos por versão e os localizadores constam nos recibos.

| Produto | Etapa | Job | Run |
| --- | --- | --- | --- |
| 1233 | SPEC_INTELLIGENCE | 9d97ad05-7b00-4408-9e12-13adf828c631 | c2be5ffd-e396-47c7-9b2a-f184244ecd6e |
| 1233 | PRICE_INTELLIGENCE | bbbfed67-13e4-47c7-bceb-fff0cf26b6d3 | abc5d78a-c674-424d-8dbd-c1fdd397331f |
| 1234 | SPEC_INTELLIGENCE | 5cf611e2-b99e-4a01-93a8-9509239b002f | 346810e9-1f27-4768-ac12-cf1742d89f46 |
| 1234 | PRICE_INTELLIGENCE | cf0a7fde-58d9-4291-bcf4-66d2c6b904a4 | 71807a55-2f27-4c16-9719-150dd6e6a681 |

Os valores de tabela valem de 04/12/2026 a 04/01/2027. Bônus, pintura e FIPE não entram no MSRP. As evidências estão vinculadas ao finding EX faac591b-bc55-4367-a435-fd5315cbe705 e ao finding SX preexistente 38d9fe12-b9bb-45ef-a897-970ec83cb349. O fluxo de publicação SUPERVISED preserva a decisão humana e utiliza a vigência comprovada. A publicação permanece pendente e não foi simulada com identidade humana. Para mais Specs é necessária outra evidência aplicável ou maior cobertura do extrator.

O Flight Control permaneceu na revisão 657. Os quatro jobs não fizeram chamadas OpenAI nem reservas. Antes e depois havia 65 reservas, 16 UNKNOWN com exposição de US$ 18,451894 e custo histórico registrado de US$ 2,698340. Custo incremental de inferência de US$ 0.

## Deploy e validação

Seis migrações QA de 20261222135810 a 20261222140736. A ativação foi 20261222140055. A entrega alterou o código SQL do worker e do planner em Staging. Não houve troca de imagem Railway nem implantação de Web. As duas últimas migrações detalharam os destinos e reforçaram a validação do ator e de preços posteriores. O ciclo subsequente foi simulado com rollback.

O teste SQL de 22/12 usa as condições daquela captura e da política 657. Passou com marca e agente OFF, retorno ON, fonte estável, conflito em campo já preenchido, omissão, ausência explícita, revisão existente, preço vencido, teto zero, retomada transacional, três marcas e deduplicação. Em duas sessões SQL concorrentes, a segunda tentativa de obter a trava qa_s28e_claim retornou false. Não houve reinício físico do serviço nem cobrança de teste. O teste depende dos dados atuais de QA e deverá usar nova referência se houver mudança de snapshot ou decisão.

Typecheck e build passaram. A suíte global apresentou 1.616 testes aprovados e 11 falhas no core, incluindo cache de reconciliação de preço. Lint apontou 8 erros e format:check encontrou 1.128 arquivos. Nenhum arquivo TypeScript foi alterado.
