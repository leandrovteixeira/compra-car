# Sprint 28 — aceite final em QA

## Parecer

**Aceite parcial da Sprint 28.** A integração financeira do Watcher, a recuperação da fila RSS e a investigação automática de Price foram comprovadas no Worker real de QA. Permanecem lacunas de evidência e 16 tentativas FIPE interrompidas antes da correção de permissão; o limite configurado de uma tentativa por janela foi preservado.

A execução agendada das **18h BRT de 30/12/2026** foi acompanhada sem dispatch artificial até seu fechamento. Recorte operacional: **21:00–22:01 UTC / 18:00–19:01 BRT**. Ao final não havia job ativo nem reserva nova pendente. Às 22:00:34 UTC, o cron natural registrou WAITING_SCHEDULE, allowed=false e inserted=0; o Consumer registrou IDLE às 22:00:43. A próxima janela é 03h UTC / 00h BRT. A observação operacional das outras três janelas diárias permanece pendente.

**Nenhum dos 52 produtos ganhou novo vínculo canônico, MY, preço publicado ou Spec aplicada nesse recorte.** Surgiu um finding comercial MMV acionável. Os resultados negativos de investigação e o número de jobs concluídos não são contados como enriquecimento.

## Recibos

- [Baseline anterior à janela](sprint-28-final-baseline-qa.json).
- [Operação, jobs, fontes, revisões e matriz por marca/agente](sprint-28-final-operations-qa.json).
- [Reservas, autorizações, sends, uso e settlement](sprint-28-final-financial-qa.json).
- [Todos os 52 produtos, etapas, lacunas e próxima ação](sprint-28-final-products-qa.json).
- [Versões efetivamente implantadas, configuração de origem e rollback](sprint-28-final-release-qa.json).

Os JSONs contêm IDs, horários, hashes e proveniência. Conteúdo completo das fontes permanece nos snapshots autorizados do sistema.

## Política e ambientes preservados

Política **701**, hash **c704e2d3a7b96dcb102e15304db660e8**, inalterada: SUPERVISED, sem pausa, Watcher ON, autoRun OFF, quatro janelas em America/Sao_Paulo (00h, 06h, 12h, 18h), Generation Classifier OFF, cinco marcas ON e Ford OFF. Limites: US$0,10/dia, US$10/mês, US$0,10/dia por agente, concorrência global um e por marca um.

autoRun=false permite a janela agendada válida; a função compartilhada foi testada também fora da janela. O cron a cada cinco minutos faz polling e deduplicação da janela.

Somente o projeto Railway Compra Car QA (ebeddc5e-bb68-4fce-96b3-a43bb9e4d387) e o Supabase QA (shfsjyjxmgwnlexmdkcs) foram utilizados. O ambiente interno desse projeto Railway se chama production; ele pertence ao projeto QA. **Production real e Legacy não receberam alterações.**

Hashes de produtos, MMVs, MYs, vínculos FIPE, Specs, preços publicados e arquivo permaneceram iguais ao baseline. Nenhuma decisão humana foi criada ou apagada. Os 69 registros financeiros anteriores permaneceram; nenhum foi reconciliado durante esta tarefa. Foram acrescentadas 15 reservas com seus recibos.

## Matriz de causas e gates

| Ponto                  | Antes                                                                     | Depois                                                                                 | Proteções preservadas                                                         |
| ---------------------- | ------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Watcher AI             | Adaptador financeiro global ausente; execução antiga bloqueada            | Mesmo flight-paid do agent-worker existente, com reserva, hash, gate e uso medido      | AI Gate, limites globais/agente, UNKNOWN, um send, concorrência, idempotência |
| Scheduler              | Chamada do relógio privado sem permissão; SQLSTATE 42501 na janela        | RPC restrito ao serviço possui a chamada interna; cron natural confirmou ADMITTED      | Helper interno privado, política armazenada e dedupe                          |
| Projeção de política   | Invoker de FIPE alcançava helper privado sem permissão                    | Projeção pura, restrita ao serviço, executa seu helper na fronteira correta            | Nenhuma autorização, fonte ou limite financeiro ampliado                      |
| Price sem FIPE         | Candidate ainda exigia mapeamento FIPE confirmado                         | Investigação usa MMV ativo e MY canônico; FIPE independente                            | Validação comercial e publicação inalteradas                                  |
| Rótulo de produto      | Igualdade textual com marca/versão canônica bloqueava produtos vinculados | Pedido de investigação usa identidade do MMV registrado e conserva o rótulo do produto | Vínculo, marca canônica, MY ativo, fonte, período e revisão                   |
| Cache de elegibilidade | Motivo de dependência antigo podia durar uma hora após a correção         | Versão do contrato provoca reavaliação limitada no polling natural                     | LIMIT um alvo por passagem; chave semântica preserva trabalho pago anterior   |
| Revisão já decidida    | Cache deixava de visitar entidades após a decisão                         | Reconciliação inclui projeções não terminais com decisão registrada                    | Limite quatro, diário append-only, decisões e evidências intactas             |
| Lacunas dos produtos   | Diagnóstico fragmentado por agentes                                       | 52 produtos / 312 etapas com responsável, motivo, recuperação e caminho manual         | Fatos canônicos e contrato de ação ao vivo                                    |

Os hashes de qa_price_review_contract, qa_price_my_proof_valid e qa_review_actionability permaneceram iguais. Não houve alteração dos validadores de integridade, aprovação ou publicação.

## Watcher: janela natural e recuperação

A auditoria anterior identificou Watcher OFF nas políticas após 14/12, incluindo a 696. A política 701 o reativou em 30/12 às 18h36 UTC. Nesta janela, a flag de enqueue e o contrato RECOVERY_V1 foram confirmados pelos recibos naturais. A saúde operacional acompanha autorização, job, coleta, análise e handoff; o cron isolado não comprova ingestão. Contexto: [auditoria anterior](AUTONOMY_COVERAGE_QA.md).

O Consumer processou as **oito janelas já pendentes e a janela atual** pelos crons naturais de 18h, 18h05 e 18h10. Os nove batches foram COMMITTED, com checkpoint e sem falhas: **180 observações, 21 NEW e 159 UNCHANGED**. Artigos: **374 → 395**; revisões: **381 → 402**. Nenhum fingerprint inválido foi encontrado.

O primeiro lote criou 20 itens. Uma notícia adicional entrou na fonte entre os crons e gerou o 21º item. Os crons seguintes registraram IDLE ou inserted=0, comprovando ausência de duplicação de janela e de notícia.

A recuperação lê o RSS disponível no momento da coleta. O recibo conserva CURRENT_FEED_ONLY: a cobertura editorial dos dias perdidos exige uma fonte arquivada. Não se apresenta a data antiga do slot como prova de captura histórica.

As 54 revisões ainda sem análise se dividiram em **nove com marca habilitada literal** e **45 fora desse escopo**. As nove passaram pelo Worker e pelo orçamento: GWM quatro, Volkswagen duas, BAIC duas, Jeep uma; Kia não tinha nova notícia elegível nesse lote.

Resultado: nove análises concluídas, três eventos literais e nenhum lead comercial brasileiro qualificado para criar novo handoff. O VW Up foi classificado no exterior; os outros dois eventos são industriais e não identificam modelo. Notícias não criaram MM, MMV ou produto.

As 39 falhas históricas permanecem rastreáveis: 23 EVIDENCE_INVALID, dez UNCLASSIFIED_FAILURE, cinco INVALID_OUTPUT e uma AUTH_REJECTED. Nova revisão de fonte ou complemento auditável permite reavaliação. Repetição paga da mesma evidência permanece bloqueada.

## Operação por agente

| Agente      | Base / elegibilidade observada                      | Processamento real na janela                                                                                      | Resultado e próxima ação                                                                                               |
| ----------- | --------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Watcher     | 9 notícias no escopo; 45 excluídas por marca        | 9 análises, 9 recibos de uso                                                                                      | 3 eventos literais; 0 novo handoff comercial BR; aguardar fonte nova/janela                                            |
| Brand / MMV | 5 marcas monitoradas; 7 produtos sem MM e 8 sem MMV | 7 Source Monitor nas 5 marcas, 1 Brand Connector e 1 MMV                                                          | 1 finding MMV GWM HAVAL H6 PHEV34; decisão humana disponível; 0 identidade aplicada                                    |
| FIPE        | 44 produtos com MMV; 26 sem confirmação             | 31 alvos MMV: 15 concluídos, 16 falhos; 277 requests e 170 observações de valores                                 | 0 novo vínculo confirmado; Parallelum continua secundária; 16 falhos aguardam janela/evidência                         |
| MY          | 35 produtos sem MY canônico, incluindo 8 sem MMV    | 0 novo job MY                                                                                                     | Identidade e prova literal de MY/complemento manual; nenhuma inferência pelo produto ativo                             |
| Price       | 21 sem preço vigente; 7 com identidade/MY prontos   | 6 novas investigações pagas, 1 resultado anterior reutilizado; 6 observações determinísticas de preços existentes | 4 novos PRICE_NOT_FOUND, 2 novos INSUFFICIENT_OFFICIAL_EVIDENCE; 0 publicação                                          |
| Spec        | 17 com MMV/MY; 35 dependem de identidade/MY         | 5 runs, 14 IDs distintos processados                                                                              | Sem nova cobertura aplicada; 4 coberturas anteriores permanecem parciais; fonte/escopo de versão/MY ou cadastro manual |

A matriz por marca e os IDs efetivamente associados aos produtos constam no recibo operacional. A fila FIPE também inclui um MMV do catálogo fora dos 52 produtos ativos; ele não foi contado como enriquecimento dos 52.

As duas incompatibilidades de permissão surgiram na nova integração e foram corrigidas durante a janela. As 16 falhas de FIPE ocorreram entre 21:00:06 e 21:11:59 UTC por 42501 na projeção de política. Depois da correção, houve execução FIPE com sucesso em GWM, Volkswagen e BAIC. Jeep conserva os 14 recibos falhos dessa janela. O máximo configurado é uma tentativa por janela: próxima avaliação **31/12 às 00h BRT / 03h UTC**, ou evidência nova elegível. O retry_at técnico de um minuto não sobrepõe esse limite.

## Matriz de cobertura dos 52 produtos

Cada célula mostra antes → depois. “Sem FIPE” conta produtos com MMV. “Sem Spec” conta ausência de registro de cobertura.

| Marca      | Ativos | Sem MM | Sem MMV | Sem FIPE | Sem MY canônico | Sem preço vigente | Sem registro Spec |
| ---------- | -----: | -----: | ------: | -------: | --------------: | ----------------: | ----------------: |
| BAIC       |      2 |  0 → 0 |   0 → 0 |    0 → 0 |           0 → 0 |             0 → 0 |             0 → 0 |
| GWM        |     10 |  1 → 1 |   2 → 2 |    7 → 7 |           9 → 9 |             5 → 5 |           10 → 10 |
| Jeep       |     22 |  6 → 6 |   6 → 6 |  13 → 13 |         19 → 19 |             7 → 7 |           20 → 20 |
| Kia        |      2 |  0 → 0 |   0 → 0 |    0 → 0 |           0 → 0 |             0 → 0 |             0 → 0 |
| Volkswagen |     16 |  0 → 0 |   0 → 0 |    6 → 6 |           7 → 7 |             9 → 9 |           16 → 16 |
| Total      |     52 |  7 → 7 |   8 → 8 |  26 → 26 |         35 → 35 |           21 → 21 |           46 → 46 |

Os 27 sem MY da auditoria anterior eram produtos com MMV. Incluindo os oito sem MMV, o total é 35. São 20 sem preço publicado e 21 sem preço vigente: Compass 616 conserva preços históricos expirados. Nenhum foi removido ou republicado.

Spec: quatro registros CONFIRMED com motivo parcial, dois PENDING_REVIEW e 46 sem registro. Portanto, 48 não têm cobertura confirmada; os quatro parciais também têm trabalho remanescente. Valores legados presentes em 51 produtos não comprovam cobertura validada.

A reconciliação registra **155 etapas resolvidas por fatos existentes, 152 INVESTIGATING, uma WAITING_HUMAN e quatro PARTIAL**. As 312 etapas têm responsável, motivo, recuperação, próxima avaliação e caminho manual. Não há lacuna sem acompanhamento. O estado de um job de marca não é apresentado como sucesso por produto.

Arcfox 1296/1297 mantêm R$129.900/R$139.900, publicação privada e vigência existentes. Os jobs determinísticos apenas observaram os preços; os hashes dos produtos e preços publicados permaneceram iguais.

## Finanças e concorrência

| Agente     | Chamadas reais | Custo conciliado |
| ---------- | -------------: | ---------------: |
| Watcher    |              9 |      US$0,001183 |
| Price      |              6 |      US$0,001646 |
| Total novo |             15 |  **US$0,002829** |

Todas as 15 reservas terminaram COMPLETED com PROVIDER_USAGE. Houve uma decisão ALLOWED por job, uso/token registrado e hash vinculado à autorização. Reservas novas PENDING=0 e UNKNOWN=0; as 16 UNKNOWN anteriores permaneceram intactas. Total histórico de reservas: 69 → 84; custo histórico registrado: US$2,699200 → US$2,702029.

Exemplo Watcher: job **16ac7a92-b143-4722-bf87-74c52fe0553c**, reserva **601702b2-675e-4625-8465-c2b808d7e406**, máximo US$0,002111, HTTP 200, 221 tokens de entrada e 49 de saída, custo US$0,000167. O recibo contém request ID, response ID, hash e settlement.

Exemplo Price sem FIPE confirmada: job **57f93e68-27c3-4638-82c9-fef8ca4a7438**, produto 1241, HTTP 200, custo US$0,000248 e PRICE_NOT_FOUND. O produto 1240 reutilizou seu job anterior, sem novo send apesar da normalização do pedido.

Modelo e contabilizador existentes: gpt-4.1-mini-2025-04-14. Envelope medido em bytes com margem de 1024, total até 8192, saída 800 tokens, uma chamada sem tools. Watcher possui teto técnico até US$0,005, limitado pelos valores explícitos da política. O gate continua obrigatório; não existe aprovação por job substituindo preflight.

O USD é calculado a partir do uso real retornado pelo provedor e da tabela do modelo: US$0,40 entrada, US$0,10 cache e US$1,60 saída por milhão, conforme [documentação oficial](https://developers.openai.com/api/docs/models/gpt-4.1-mini). A conciliação é por usage; a fatura consolidada do provedor é um documento separado.

Nenhum par de intervalos de execução de Agent Worker/RSS se sobrepôs no recorte auditado. Nos 485 polls de desempenho capturados até 22h01 UTC, máximo 6301 ms e p95 4927 ms; não houve AGENT_JOB_CLAIM_FAILED ou SQLSTATE 57014. O crawler conservou seus limites e registrou fronteiras pendentes, incluindo 206 URLs VW e 28 GWM.

## Revisões e evidência atual

Foram verificadas **56 entidades pelo contrato ao vivo**: 49 INVESTIGATING, duas HUMAN e cinco DECIDED. As cinco decisões são anteriores; não houve nova decisão no recorte. Um cache FIPE ainda mostrava HUMAN para uma decisão já registrada. A correção compartilhada o reconciliou naturalmente para DECIDED e preservou seu diário. Divergências finais de status entre cache e contrato ao vivo: zero.

Novo finding: **0fbae15d-f348-4f39-b80f-abd0c5c155c7**, GWM HAVAL H6 PHEV34, decisão humana disponível. Identidade, MY, preço, condições e período continuam sujeitos à comprovação e aos validadores existentes.

Os sete gaps Price prontos terminam com motivo de fonte específico: cinco PRICE_NOT_FOUND_IN_OFFICIAL_EVIDENCE (um resultado reutilizado) e dois INSUFFICIENT_OFFICIAL_EVIDENCE. Esses resultados têm escopo nas evidências oficiais examinadas. Nova URL, conteúdo, identidade, período ou refresh elegível reabre avaliação; a mesma evidência não provoca nova chamada paga.

## Validação e deploy

SQL em QA com rollback passou:

- watcher_global_financial_contract.sql: fixture isolada reproduzível, janela, reserva atômica/única, hash adulterado, um send, checkpoint, custo medido, settlement idempotente, UNKNOWN, orçamento e legado fechado. Nenhum HTTP.
- watcher_scheduler_service_boundary.sql: papel service_role real, helpers privados e política 701 imutável.
- price_investigation_canonical_scope.sql: sete alvos, identidade canônica, pedido limitado, ausência de FIPE, preços existentes protegidos e hashes dos validadores intactos.
- review_terminal_projection.sql: decisão existente atualiza projeção e diário, limite quatro, zero provedor.
- Rollback completo guardado por hash ensaiado em transação revertida.

Testes dirigidos do Watcher/credenciais/drain passaram em nove casos; Agent Platform passou em 39. Guards do build Railway passaram. Typecheck global (nove pacotes) e build global passaram. Lint global tem sete erros preexistentes; teste global terminou com 1698 aprovados e dez falhas fora do fluxo alterado; format global tem 401 arquivos preexistentes pendentes. A formatação dos novos relatórios/JSONs é verificada separadamente. Os últimos ajustes são SQL; nenhum TypeScript mudou após os checks globais.

Checks Supabase de segurança, performance e saúde terminaram completos, sem issue crítica. A inspeção visual Web permanece PENDENTE: o helper de computador estava indisponível. Não houve mudança de layout nesta entrega. Node local 24 difere do Node 22 requerido pelo repositório; a validação Railway usou o build do serviço.

Worker: binário **2b3416fc0da1c542c7be019289dea5a29e7a15af**, release **69f7a968-82fd-41d4-aabe-c462fc98806c**. Consumer: binário **088acc7ad4f4e78a6d0d8b22c3a1a7e07ec5555c**, release **27a04855-31b1-4152-9316-f9ce4deaf922**, cron inalterado. Scheduler conserva seu binário RECOVERY_V1; a correção reside no contrato SQL. Web permanece no binário **07ac5427f750c586ac86377d63cf149419652ff6**. Deploys de cron posteriores são execuções da imagem, não novas alterações de código.

Migrations QA aplicadas: 20261230201314, 20261230201509, 20261230202053, 20261230202732, 20261230203342, 20261230204855, 20261230205135, 20261230210351, 20261230211201, 20261230212638 e 20261230213453. Não houve TRUNCATE, reset ou remoção de histórico.

## Rollback e pendências de aceite integral

[Rollback SQL](../../supabase/rollback/qa_watcher_global_flight_integration.sql) restaura as definições anteriores com guards contra mudanças paralelas. Exige coordenar os binários anteriores, interromper novas admissões no serviço e drenar investigações WATCHER/PRICE antes da restauração. Mantém schema aditivo, tipos necessários aos recibos WATCHER já gravados, dados e todo o histórico financeiro. O serviço antigo de IA permanece inativo e o claim legado permanece fechado.

Pendências observáveis:

1. Reavaliar os 16 alvos FIPE na próxima janela permitida; origem secundária não substitui confirmação oficial.
2. Concluir as duas decisões MMV disponíveis e obter evidência oficial das demais identidades/MYs ausentes.
3. Complementar fontes/versões/MYs/vigências dos sete gaps Price investigados; as outras lacunas dependem de identidade/MY.
4. Validar cobertura Spec remanescente, inclusive os quatro registros parciais, usando a tela existente e fontes aplicáveis.
5. Recuperar notícia histórica somente com fonte arquivada; manter as 39 falhas antigas sem replay pago de evidência inalterada.
6. Observar as próximas janelas naturais e concluir a inspeção visual Web.

A integração e os controles funcionaram na execução real. O aceite integral de autonomia e enriquecimento nas cinco marcas depende dessas evidências e das próximas progressões, registradas por produto nos recibos.
