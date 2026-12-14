# ADR 28E · Operação contínua em QA

[Homologação posterior com interrupção durante RUNNING e estado final da revisão 382](S28E_HOMOLOGACAO.md)

Decisão de 14/12/2026. Web e Worker permanecem em branches independentes.
O código da Web está em `feat/s28e` e as migrações e testes SQL em `feat/s28e-worker`.
O único destino é Compra Car QA. No Railway o ambiente desse projeto se chama
`production`. O projeto Compra Car Production ficou fora do piloto.

## Atualização de 14/12/2026 · Frequências e confirmação após restart

O dropdown envia o número de execuções por dia. As políticas aceitam 0, 1, 2, 3, 4, 6, 8, 12 e 24. Os valores positivos dividem 24 em intervalos inteiros. Mantemos o mesmo scheduler e a chave de marca e agente em `qa_s28e_windows`.

O preflight exige leituras estáveis de política e orçamento, limites dentro dos tetos de QA, concorrência unitária e a negativa correspondente ao modo. A sonda sem job exige OFF com pausa ou DISABLED, SHADOW em simulação, AUTHORIZATION_REQUIRED em SUPERVISED e DISPATCHER_UNAVAILABLE em AUTONOMOUS. Somente a RPC do Gate recebe a sonda. Uma autorização, redirecionamento, falha de transporte ou resposta desconhecida impede o boot. O despacho real continua sujeito ao Gate e ao Budget Control.

O loop existente tenta confirmar jobs Ford anteriores ao boot após 60 segundos de inatividade. Exige permissão atual, nenhuma reserva, um run determinístico concluído, bundle e resumo idênticos, recibo e snapshot compatíveis. A transação serializa a confirmação e grava o histórico. A execução permanece bloqueada se o resultado não puder ser comprovado. [Ensaio e limites](S28E_RESTART.md).

## Agenda e despacho

O Flight Control grava frequência, hora inteira e Auto run em
`profiles.agentSchedules` de uma nova revisão. A gravação exige administrador ativo,
versão corrente e permissão de edição de QA. Um conflito restaura o valor anterior
e recarrega a política. Configurações ausentes significam Manual e Auto run desligado.
Switch, modo, pausa, marca e admissão financeira continuam valendo.
Manual com Auto run ligado admite trabalho por evento. Com os dois desligados,
um job pode permanecer enfileirado até uma janela ou uma edição de política.

O poll do Worker usa o dispatcher existente. Cada escopo habilitado tem relógio
persistido em `qa_s28e_windows`. A primeira consulta dentro da hora civil libera
o trabalho daquela janela. Não há reposição de horas anteriores. O checkpoint
desconsidera polls repetidos sem alteração de dependências, relógio ou política.
A chave do job identifica o escopo e a evidência. A reserva de concorrência é
serializada no banco. Para uma âncora 06h, a consulta em QA retornou os horários
abaixo em America/Sao_Paulo.

| Frequência | Horários |
| --- | --- |
| Manual | Sem janela |
| 1x | 06h |
| 2x | 06h, 18h |
| 3x | 06h, 14h, 22h |
| 4x | 06h, 12h, 18h, 00h do dia seguinte |
| 6x | A cada 4 horas |
| 8x | A cada 3 horas |
| 12x | A cada 2 horas |
| A cada hora | 24 janelas por dia |

O Watcher compartilha a janela e o bloqueio global. A fonte RSS única Motor1
continua no consumidor já existente, a cada cinco minutos, com uma leitura por
janela para as marcas habilitadas. O cron antigo só pode reconhecer uma janela
liberada. É uma exceção à fila agent_jobs. O Generation Classifier mantém
a recusa de admissão paga no ambiente. As agendas desses agentes não constituem
autorização para executar inferência. Specs exige documento verificado e aplicável.
Não há nova fila, tela ou aprovação.

## Evidências Ford

O filtro do piloto estava no adaptador, com produto 1236, e a preparação fixava
a URL XLS. O catálogo passou a consultar produtos ativos com MMV e proposta
canônica por MY. O [Monte o Seu](https://www.ford.com.br/compre-o-seu/monte-o-seu-novo/?nameplate=Ranger_FBR)
informou 11 versões Ranger. O extrator automático valida seis configurações
XL 2.0 Diesel 4x4 pela coincidência da chave com a carroceria CH, CS ou CD, câmbio
MT ou AT, rótulo e ano da versão. O ano geral 2026 não decide o MY do item.
Chaves duplicadas e versões divergentes ficam fora. O Worker reconfere a oferta
na URL oficial e valida valor e hash antes de persistir. Não há fallback pago.

| Escopo | Resultado em QA |
| --- | --- |
| Ranger XL CH MT 2027 | Produto 1288, NEW_PRICE de R$ 248.600 |
| Ranger XL CH AT 2027 | Produto 1289, NEW_PRICE de R$ 258.600 |
| Ranger XLS 3.0 V6 2027 | Produto 1236, proposta anterior de R$ 309.600 preservada |
| XL CS MT e AT, XL CD MT e AT, XLS 2.0 | Mapeamento FIPE pendente |
| Raptor | Sem MY canônico |
| Nove Transit City, Chassi e Minibus | Sem preço exato verificado nas páginas consultadas. O configurador consultado não listou a linha Transit |
| E-Transit Furgão L3H3 350L | Vínculo 003514-9 confirmado. Três MY FIPE pendentes, sem produto |

A decisão da E-Transit gerou candidatos 2024, 2025 e 2026. O job FIPE
`b5167f78-f322-44c4-83b9-cbe1b063ee93` registrou a necessidade de MY.
O finding de mapeamento sem espelho de revisão mantinha um segundo bloqueio.
A proposta reconhece agora o aceite do candidato com vínculo confirmado do mesmo
código e MMV. O checkpoint inclui o estado da FIPE. Restou FIPE_MY_PENDING,
com reviewBlocked falso e nenhuma fonte MY reutilizável. O Cadastro de Modelos
não tinha produto a projetar. As decisões históricas foram preservadas.

A vigência do Price em todas as marcas vem de created_at do finding no calendário
de São Paulo. A XLS registrada em 14/12 às 00h52 UTC corresponde a 13/12 local.
Os novos findings correspondem a 14/12 local. As propostas aguardam o operador.
Nenhum preço foi publicado como parte do teste.

## Operação e limites

O piloto usou Ford em WATCH, revisão 291, Auto run e Gate fechado.
Seis jobs concluídos. Duas aplicações automáticas de MY e dois novos produtos.
Os IDs estão na tabela abaixo.

| Etapa | Job | Run |
| --- | --- | --- |
| BRAND_CONNECTOR  | e4c30e56-d027-4c06-9eac-3e72d08d3163 | 9ca874a0-5158-4a6d-825d-350cd964ce62 |
| MMV_DISCOVERY  | c00aaf86-f043-4cc6-8eb2-bd16262e4c36 | 495ae24b-32b1-40b1-a9de-0d666e2abb53 |
| PRODUCT_YEAR XL 2.0 CH Diesel 4x4 MT | 00c06de4-c0af-4a83-96e9-e596fe295fb0 | 0af463f2-7470-4f75-a687-c8e9fdb03225 |
| PRICE_INTELLIGENCE XL 2.0 CH Diesel 4x4 MT | e41c5f4e-7399-418f-a5d5-792f488fc968 | 8ab4a122-8120-4350-969b-f72b0b5351d3 |
| PRODUCT_YEAR XL 2.0 CH Diesel 4x4 AT | 0f9cfd33-7041-4384-967f-2719dacff942 | 07377dff-9650-406d-be58-a572549882cf |
| PRICE_INTELLIGENCE XL 2.0 CH Diesel 4x4 AT | 0dfef563-ddd8-402c-9658-4544eb8f8c85 | 5651b84e-a890-4fb7-ae42-c4d5c9b8601c |

A revisão 292 restaurou integralmente os perfis da 258, modo DISABLED, pausa,
Ford OFF e Gate OFF. Zero jobs ativos. Limites de US$ 10/mês, US$ 1/dia,
US$ 0,50 por agente/dia e um slot global. Custo de inferência US$ 0.
As 63 reservas mantiveram o mesmo hash e os 100 eventos de uso foram preservados.

## Verificação

- Web `8490eff2`, deployment `c661623c-e79a-4c01-a49c-5d7abb12c735`.
  Worker `745c0417`, deployment `1bdb9d1b-2ab5-468c-bd77-36663216554a`.
  Ambos SUCCESS. O Worker voltou após restart com a fila vazia.
- Teste transacional em QA com rollback em scripts/agents/test/s28e-rollback.sql.
  Inclui agenda, isolamento, concorrência, Watcher e replay Ford sem novos jobs.
  Não houve interrupção de job em execução. Um RUNNING órfão exige reconciliação
  antes de uma repetição que possa duplicar efeitos.
- Chromium local com HTML dos componentes e CSS do build em 390 e 1280 px.
  Drawer à direita e 16 seletores sem corte. Rota QA redirecionou ao login.
  PENDENTE homologação autenticada e aprovação real de preço.
- Typecheck e build passaram nas duas bases. Testes focados e gates Railway passaram.
  Regressão global ainda vermelha. No core, 7 falhas e 1115 sucessos na Web,
  12 falhas e 1605 sucessos no Worker. Lint e format:check também falharam nas
  duas bases. Nenhuma reformatação em massa foi aplicada.
