# Sprint 28B — diagnóstico do primeiro Price pago

Investigação em 2026-12-12. Correção local em `fix/s28b-price-recovery`,
base exata do Worker `d16721a71f121479b0bc5f08b09e849d168e3e93`.
Sem deploy, migração, nova geração paga ou alteração em Produção/Legacy.

## Resultado e causa

**Causa-raiz original não demonstrável. NO-GO para retomada paga.**
O defeito demonstrado de observabilidade é o descarte de exceções pelo
`safePriceFailure`, seguido da classificação genérica no journal do Worker.
Isso não demonstra qual exceção original ocorreu nem permite tratá-la como resolvida.

Última etapa comprovada: o SDK Responses entrou no fetch protegido e a RPC
do Global AI Gate registrou `ALLOWED` para o job/hash autorizado. Esse registro
é anterior ao envio ao provedor; não prova que o Worker recebeu a decisão nem
que o POST chegou ao provedor. O estado histórico de envio permanece **incerto**.
Não há HTTP status, request ID, response ID ou resultado persistido recuperados.
Não atribuir a falha a timeout, parsing, persistência, falta de acesso ao modelo
ou erro HTTP apenas por duração, exceção genérica ou ausência de recibo.

## Correlação da tentativa original

- Projeto Railway: Compra Car QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`.
  O ambiente interno se chama `production`, mas pertence ao projeto QA;
  o projeto Compra Car Production não foi consultado ou alterado.
- Deployment `e1969d87-62af-4517-8a06-58b87f377929`, serviço
  `0090397d-6b8b-464b-bf7b-9dff89967526`, réplica
  `1d9e3ca1-714a-4588-9fa9-7680fae5a675`.
- Job `51b05c0b-4fa3-47d5-9940-563def84dc56`, Kia Niro EX MY2027,
  produto `1234`, MMV `14964f81-910d-4aa6-95af-1e6db5d059f7`.
- Aprovação `68ecac79-a680-4320-894e-d897f9b80e63`, política 37.
- Hash congelado, hash recalculado do wire e autorização coincidem:
  `f2d0ed4c94136048ea862f6e6b43db9b2ed247ba1c9744d5782b25bf30e04a0d`.
- Hash do contador:
  `b404395fc243209b14c8de38b529c70eb85ca2e413e7800d7f002216f07262b2`.
- Modelo solicitado `gpt-5.6-luna`; SDK fixado `openai@6.49.0`.
  `store:false`, sem background, limite de 1100 tokens de saída,
  `maxRetries:0`, timeout de SDK de 45000 ms. Não há polling/retrieve
  nesse caminho compacto. Execução background não é aplicável a esta chamada.

| Horário UTC em 2026-12-11 | Evidência |
| --- | --- |
| 21:19:56.198509 | Job claimed |
| 21:19:59.595123 | Gate `COUNT_ALLOWED`, evento 30 |
| 21:20:00.979442 | Autorização de execução registrada |
| 21:20:00.995782 | Reserva de US$ 0,003041 criada |
| 21:20:01.180417 | Gate `ALLOWED`, evento 31 |
| 21:20:02.001045 | Job FAILED, run_id nulo |
| 21:20:02.282 | Logs publicados: duas fontes obtidas e PRICE_AGENT_FAILED |
| 21:20:02.366524 | Reserva encerrada como UNKNOWN |
| 21:20:02.564700 | Lote fechado por SEND_OUTCOME_UNCERTAIN |

O journal central registra 5762 ms e erro genérico. Logs de claim, fontes e
falha têm o mesmo horário de ingestão; não são cronômetros das etapas.
O contador retornou um valor válido, pois a admissão só ocorre depois dele.
O valor bruto não foi persistido. O algoritmo e o teto reservado permitem
reconstruir 334 tokens brutos / 401 com margem; isso é **reconstrução**, não
um recibo oficial recuperado nem custo realizado.

RailQL consultou runtime, DNS, fluxos e spans na janela 21:19:50–21:20:10 UTC.
DNS OpenAI retornou NOERROR às 21:19:59.656; houve tráfego TLS bidirecional.
Não há spans. Os fluxos TLS não expõem URL, HTTP status ou IDs e não permitem
separar inequivocamente o contador da geração nem atribuir custo.
O sinal 143 às 21:19:19 ocorreu no deployment anterior `67e7e129…`, outra
réplica; não é evidência de abortar este job.

## Correção local

Contexto assíncrono por tentativa acompanha configuração, fontes, validação,
contador, admissão, SDK, Gate, transporte, uso, parsing, persistências e
conclusão do job. Usa os logs existentes e `agent_jobs.error.diagnostic`,
sem tabelas, filas, autorizações ou mecanismos financeiros adicionais.
O journal central histórico permanece uma classificação resumida; o detalhe
fica no erro do job e no log `PRICE_DIAGNOSTIC`.

Registra etapa, código normalizado, HTTP status, request/response IDs quando
disponíveis, duração, job/tentativa, modelo/hash, contador e tokens recebidos.
Estados de geração: NOT_STARTED, STARTED, RESPONSE_RECEIVED, UNCERTAIN.
Uma falha HTTP do contador mantém a geração NOT_STARTED. Rejeição do Gate
também não vira envio. Timeout/aborto após iniciar envio mantém incerteza.
Resultado tem estados NOT_PERSISTED, PERSISTING, PERSISTED, UNCERTAIN;
uma gravação que lança exceção pode ter sido parcialmente aplicada.
Falha na conclusão do job preserva a evidência de resultado já persistido.
Respostas incompletas/falhas são distinguidas de JSON inválido.

Não serializa exceções, stacks, bodies, credenciais, headers completos,
prompts ou saída completa do modelo. Mantém o wire congelado, limites,
autorização financeira e política de zero retries existentes.

## Reconciliação e recuperação

Reserva `e385738b-8334-4856-b33e-4f1c94a206ce`: **UNKNOWN**, US$ 0,003041,
actual_cost_usd/reconciled_at nulos, sem evidência vinculada.
As tabelas QA de uso por minuto e custo diário estão vazias, e não existe
chave Price no registro financeiro. Não foi encontrada OPENAI_ADMIN_KEY no
ambiente ou nos arquivos de QA examinados; não foi possível obter novos
agregados diretamente do provedor. Ausência de importação não é uso zero.
Nenhuma reserva foi liquidada, liberada ou estimada como custo individual.

**PENDENTE:** obter evidência de provedor por chave/janela e, se disponível,
request ID/resultado original. Agregados sozinhos não estabelecem custo deste
job quando outras chamadas ou categorias puderem compor o mesmo total.
Para o EX, recuperar primeiro a resposta existente e aplicar somente as
etapas locais restantes, se houver resultado válido. Qualquer novo envio
exige prova inequívoca de que não duplica execução/cobrança e nova autorização;
UNKNOWN e a ausência de resposta não autorizam replay. Não reenfileirar,
resetar, apagar ou alterar o job original ou sua auditoria.

SX Prestige MY2027, produto `1233`, MMV `9670764e-ea37-46e0-a24d-9d20da73d9f9`:
o lote original tem jobId nulo para esse item; nenhum job/envio foi criado.
A aprovação anterior está CLOSED e não pode ser reutilizada.
O endpoint de lote atual exige exatamente dois produtos; não aceita um lote
unitário SX. Existe `qa_s28_permit_price` para autorização individual, mas
requer novo job, política compatível, saldo conservador e nova permissão.
Não é necessário reenviar o EX para usar esse caminho. **NO-GO operacional**
até investigar a falha original, validar a versão corrigida em QA e obter
autorização nova para o SX, respeitando os tetos do Soft Launch.

## Validação

- 45 testes focados aprovados: HTTP 400/401/429/500/503, falha anterior ao SDK,
  falha HTTP no contador, timeout após envio, JSON inválido após HTTP 200,
  resposta incompleta, request ID ausente, persistência falha/bem-sucedida,
  falha posterior ao resultado persistido, repetição, Gate OFF e UNKNOWN.
- PostgreSQL QA: `scripts/agents/test/s28-price-recovery-rollback.sql`
  executado com sucesso em transação revertida. Requisições sintéticas;
  nenhum SDK foi invocado. Verificou claim exclusivo, count-before-send,
  recusa de repetição, reserva UNKNOWN, fechamento após falha,
  pausa automática, ausência de segundo job e Gate OFF.
- `pnpm typecheck` e `pnpm build`: passaram.
- `pnpm lint`: 8 erros no core em arquivos não alterados por esta mudança.
- `pnpm test`: 10 falhas no core / 1573 aprovações; Turbo encerrou antes
  dos outros pacotes. Os testes focados foram executados separadamente.
- `pnpm format:check`: 440 arquivos apontados na execução inicial,
  incluindo arquivos já desformatados na base. Arquivos novos formatados;
  nenhuma reformatação em massa. Lint dos arquivos TS alterados passou.
- Ambiente local: Node 24.18.0 / pnpm 10.34.5; projeto declara Node 22.x.
  A validação no runtime hospedado continua pendente; não houve deploy.

Postflight QA: política **38 DISABLED/paused**, orçamento desabilitado,
lote CLOSED, zero jobs QUEUED/RUNNING, exatamente um job no lote original,
dois eventos originais do Gate. Job, horários e reserva originais preservados.
Gate permaneceu efetivamente OFF após rollback. Produção e Legacy preservados.
