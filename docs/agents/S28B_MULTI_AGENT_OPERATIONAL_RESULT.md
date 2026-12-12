# Sprint 28B — resultado da orquestração em QA

Em 12/12/2026 foram concluídos cinco jobs PRODUCT_YEAR no Worker compartilhado,
usando FIPE já concluído e evidências dos findings MMV canônicos. Não houve
chamada OpenAI, reserva nova ou alteração automática de catálogo.

Worker final: `05570790-351a-4e5c-9712-9e252a958baa`, commit `8187c8dc`, SUCCESS.
Build Linux passou com 10 testes MY, 33 OpenAI, quatro recibos/contexto e 26
Worker (73 testes), além dos typechecks. Startup confirmou Gate OFF,
providerAttempts=0 e início normal do loop.

Web final: `153bc73e-3e4e-46b0-9222-db2def95de54`, commit `6c64ee3d`, SUCCESS,
health HTTP200. O startup mantém a conferência do SHA e da política QA. Uma
primeira publicação recusou o SHA antigo do comando de startup; após alinhamento,
o deployment seguinte identificou ausência do artefato Next. O build foi alterado
para execução direta de Next com verificação de `.next/BUILD_ID`; o deployment
final passou no healthcheck sem alterar Gate, permissões de usuário ou orçamento.

## Resultado por identidade

| MMV | Resultado | Finding |
| --- | --- | --- |
| Jeep Compass Blackhawk Hurricane Flex | MY 2027 proposto, revisão pendente | e3555365-2fa9-4f25-b66c-4e5597ae7976 |
| Jeep Compass Serie S MHEV | MY 2027 proposto, revisão pendente | 8394ac09-1c57-4726-a1e6-9fb66a724a66 |
| Ford Ranger XL 2.0 CH Diesel 4x4 MT | MY não comprovado | 46577c3d-f866-4759-964f-8e06379b5af7 |
| Ford Ranger XL 2.0 CH Diesel 4x4 AT | MY não comprovado | af6588c3-0a6e-46db-ac8a-fe72349ec408 |
| Ford Ranger Raptor 3.0 V6 Bi-turbo 4WD AT 2026 | MY não inferido do nome | 60902bd1-05f2-4f3e-91a8-d4a9ba0eec01 |

Os cinco findings têm requires_review=true. A projeção existente de Revisões
foi ampliada no Web QA para incluir PRODUCT_YEAR_UNCERTAIN; não oferece aplicação
de MY ausente. Não se criaram decisões humanas, casos aprovados ou novos controles.

| Job original | Run final |
| --- | --- |
| 69ce4d93-6097-4edd-b7eb-d734e51df4ff | 3aae4453-46a2-4855-a4dd-d1a360b91de5 |
| 209ad06a-a822-4d3a-af1c-2482d84371e0 | 995de503-0a04-42fd-a593-413e1a469089 |
| c5b1695a-964d-4fc1-9392-062a2865a98c | f078c0aa-670b-43dd-b87d-4b6aea49eae3 |
| d769e7de-627b-412d-80e3-fd75c7732e5b | 730d074b-9822-4cec-9e99-866f1d2554c2 |
| b562de2c-5382-4741-8baf-2e0356eaf5db | 15be5a95-d255-4444-970c-53b25d6c4f4e |

Neste ciclo: MY 5 jobs concluídos; FIPE 0 novos jobs (evidência de cinco jobs
anteriores reutilizada); Price, Spec, Brand, MMV, NG e Watcher AI 0 novos jobs.
Cinco falhas iniciais foram recuperadas nos mesmos IDs, sem duplicar jobs.

## Encadeamento e limites da demonstração

FIPE concluído → MY executado → reavaliação Spec/Price registrada em cada job.
Os cinco downstreams retornaram CANONICAL_MY_REVIEW_REQUIRED. Nenhum Spec/Price
novo foi executado, porque ainda não existe MY canônico aprovado para esses alvos.
Esta demonstração não equivale a um E2E integral até gravação de Spec/Price.

As duas identidades Jeep avançaram para propostas de MY com fonte; as três Ford
avançaram para revisão de insuficiência de prova. Dependências liberadas para
execução downstream: zero, por exigência de revisão humana. A etapa MY foi
habilitada após FIPE para cinco MMVs sem depender da conciliação do Price.

Cobertura canônica permaneceu em 6 de 20 MMVs ativos (30%), seis vínculos MY e
194 produtos ativos. A cobertura por proposta/evidência de MY chegou a 8 de 20
(40%); os dois incrementos aguardam revisão. Não confundir proposta com cadastro.

Brand e MMV permanecem no contrato comum de propostas do planner e handlers da
fila compartilhada. Pesquisa paga MY, Brand/MMV e Spec pago continuam pendentes
de envelope e admissão demonstrados, além das fontes/revisões aplicáveis.
Spec nos produtos já existentes segue bloqueado por revisão ou fonte não aplicável.
NG e Watcher AI continuam sem liberação financeira. Não se abriu outro caminho pago.

O próximo Compass Longitude Night Eagle tem FIPE_FIRST_NOT_RESOLVED. O job FIPE
anterior `4076a1a0-8d71-42e6-8cdf-fac652cad2da` falhou com código genérico,
sem run, e a evidência atual mantém a mesma chave. Esse erro não é uma falha
transitória enumerada admitida pela recuperação FIPE existente; não foi repetido.

## Falha real e recuperação

Primeiro lote c87a01de-a175-4005-8873-80b00a231b8a, política 61: cinco falhas
SOURCE_RESEARCH / NOT_STARTED / NOT_PERSISTED. Fechou automaticamente na revisão 62.
A reprodução com service_role identificou SQLSTATE 42501: permissão de EXECUTE
ausente em qa_s28_price_batch_job_allowed, chamada pela validação interna do job.
O teste inicial com role privilegiada não detectou essa diferença.

Foi concedida somente a permissão necessária à role de servidor. A recuperação
45eabcfb-9bb5-4fa7-988a-f13506b01305, política 68, reutilizou os mesmos cinco jobs,
preservando a falha original em s28Planner.priorFailures e no lote encerrado.
Não havia run, bundle, reserva ou envio ALLOWED antes da recuperação.

Todos completaram com diagnóstico COMPLETE_JOB / NOT_STARTED / PERSISTED, bundles
preservados e zero decisões de envio ao provedor. Revisão 69 encerrou o lote;
revisão 71 restaurou maxAttempts=1 e manteve DISABLED/paused. O Gate permaneceu OFF
durante toda a operação; Budget Control OFF. Os oito switches permaneceram iguais
à revisão 48. A recuperação não se aplica a jobs concluídos ou enviados ao provedor.

Os dois Ranger XL reutilizaram evidência repetida entre variantes, elevando o tempo
de persistência para cerca de 46s. O repositório manteve nove evidências únicas por
finding. A versão final deduplica antes de montar o bundle; não altera o resultado
nem os bundles reais já preservados.

## Financeiro e Price preservados

Novo custo de provedor: US$0; novas reservas: zero. Três reservas Price UNKNOWN,
actual_cost_usd=null, somam US$0,009131. SX concluído e finding NEW_PRICE de
R$219.990,00 preservados; EX sem reenvio. Não há liquidação por estimativa.

Saldo conservador: US$9,990869/mês global, US$0,990869/dia global e US$0,50/dia MY.
Esse saldo não substitui envelope, autorização ou chave elegível para agentes pagos.
Não foi aumentado nenhum limite: US$10/mês, US$1/dia global, US$0,50/dia por agente,
uma vaga global e uma por marca. UNKNOWN Price não bloqueou o lote independente MY.

## Verificação

- Testes core MY: 10 passaram; Worker de reutilização/budget/persistência: 18 passaram.
- Recibos/contexto Supabase: quatro passaram; regressão OpenAI de diagnóstico/Gate:
  25 passaram, além da suíte de 33 no build do primeiro deployment.
- Integração SQL inicial e recuperação com role real passaram em rollback.
- Pós-teste real read-only verifica cinco conclusões, dois MY, três incertezas,
  diagnósticos, ausência de custo/envio/reserva e preservação do Price/limites.
- Typecheck global (nove tarefas) e build passaram.
- Lint global: oito erros da base. Suíte global: 12 falhas / 1576 passes no core;
  duas falhas de timeout em commercial-document-domain-mapping passaram isoladamente.
  As dez demais são da base. Formatação global: 436 arquivos da base apontados.
- Projeção Web completa: três falhas anteriores em outros cenários; teste novo
  de incerteza passou. Não foram alteradas expectativas desses cenários.
- Projeção com os cinco findings reais passou: cinco casos visíveis, sendo três
  incertezas sem proposta aplicável. Inspeção visual autenticada não realizada.
- Advisors de segurança: sem diferença antes/depois das alterações SQL; nenhum
  alerta referente aos helpers novos. Acesso novo restrito a service_role.

Próximo passo operacional é revisão humana das duas propostas e evidências dos
três casos incertos. Depois, reavaliar Spec/Price com fontes e admissão válidas.
Não há autorização implícita para aplicar MY ou reexecutar Price EX.
