# Sprint 28B — publicação e segundo lote Price

Base do Worker QA reconciliada: d16721a71f121479b0bc5f08b09e849d168e3e93.
A branch fix/s28b-price-recovery contém a correção anterior, diagnóstico no
transporte compartilhado dos agentes pagos, preservação de metadados no job
e preservação do bundle redigido antes da persistência canônica.
O repositório existente suporta repetir a persistência do mesmo bundle/IDs
sem chamar OpenAI; não se autoriza replay de uma geração incerta.

A migração 20261212163412 estende somente o autorizador existente para aceitar
um lote unitário do SX 1233, mantendo suporte ao lote de dois itens e rejeitando
um lote unitário EX. Gate, budgets, claim exclusivo, hash congelado, contador,
admissão, fechamento e pausa permanecem os existentes. Limites: US$10/mês,
US$1/dia, US$0,50/dia/agente, 1 job global e por marca.

Flight Control é publicado separadamente sobre sua base efetiva 48402b81,
na branch fix/s28b-price-flight-control. A gaveta de exceções exibe somente
campos permitidos de diagnóstico; prompts, bodies e propriedades desconhecidas
não são renderizados. O controle de acesso administrativo existente permanece.

Validação anterior à publicação: 29 testes do adapter OpenAI, 22 dos scripts
do Worker e 28 testes Web passaram; dois testes de replay idempotente do core
passaram. Testes PostgreSQL dos lotes de dois e de um SX passaram com rollback,
incluindo rejeição de EX unitário, repetição, UNKNOWN e pausa após falha.
Nenhuma chamada de geração foi feita nesses testes.

EX original preservado: job 51b05c0b-4fa3-47d5-9940-563def84dc56,
reserva e385738b-8334-4856-b33e-4f1c94a206ce UNKNOWN US$0,003041,
sem resposta/request ID recuperado e sem novos agregados de uso/custo importados.
O modelo solicitado foi gpt-5.6-luna. ALLOWED no Gate não prova aceitação pelo
provedor. Não há OPENAI_ADMIN_KEY nas credenciais QA examinadas para obter
novos agregados; ausência desses dados não demonstra custo zero.

Pré-lote: política 38 DISABLED/paused, budget OFF, zero jobs ativos;
SX elegível com evidenceVersion 726f9a9cddd53b1125bf552b3a3f5e1f e sem job anterior.
## Resultado efetivo

Worker que executou o SX: deployment bc0585fb-f67e-419c-8396-5871ceacab9c, commit cca08722.
Web: deployment d62ba988-8ceb-4883-879d-c1ab20977152, commit dd0aa757.
Ambos SUCCESS; startup confirmou Gate OFF e SHA esperado antes do lote.

Lote 225af2ea-13ac-47b3-8c21-3dfcffc51698, revisão 45, somente SX.
Job d9e1a43a-5454-4f8f-8038-708e4ad192e8: FAILED às 16:38:16 UTC.
Contador oficial: 337 tokens; com margem 405; teto admitido US$0,003045.
Hash congelado 7cdc8e5d1e74265ca138fe8ccf7b75fdd3266705b4a4343e1f7bff4864b92dba;
COUNT_ALLOWED e ALLOWED registrados uma vez cada. Nenhum retry.

Resposta HTTP 400, parâmetro prompt_cache_retention;
request ID req_74bd7592d5534cab9c1e03f40729fe1d, sem response ID/uso gerado.
Etapa PROVIDER_TRANSPORT, sendState RESPONSE_RECEIVED, resultState NOT_PERSISTED.
Diagnóstico persistido em agent_jobs.error.diagnostic e disponível no painel de
exceções do Flight Control para administradores. Sem bundle/resultado a recuperar.
O campo model ficou nulo no diagnóstico por validação que rejeitava pontos;
o modelo gpt-5.6-luna está comprovado pelo wire congelado. O validador foi corrigido.

Preço capturado deterministicamente: R$219.990,00, fonte oficial Kia Niro.
Não é finding validado: a chamada de identidade foi recusada. Zero findings,
run_id nulo e nenhum preço canônico aprovado ou alterado.
Reserva 631dbf2c-25bb-49e6-b25a-fb075a35db70 permanece UNKNOWN US$0,003045,
actual_cost_usd nulo. Não inferir custo zero a partir de HTTP 400.
Exposição reservada original + SX: US$0,006086, sem atribuição de custo realizado.

O lote encerrou automaticamente às 16:38:17.350222 UTC como
SEND_OUTCOME_UNCERTAIN. Revisão 46 DISABLED/paused, budget OFF,
zero jobs QUEUED/RUNNING. EX original inalterado, sem reenvio.

## Correção da incompatibilidade, sem terceira geração

O Price deixa de enviar prompt_cache_retention=in_memory ao criar novas
requisições. O envelope aceita a ausência desse campo opcional e mantém os
demais limites, autorização única, hash exato, store=false e zero retries.
Requisições antigas não são reescritas. Qualquer tentativa futura precisa de
novo congelamento/hash e lote autorizado, preservando as duas reservas UNKNOWN.
Documentação consultada: https://developers.openai.com/api/docs/guides/prompt-caching
e https://developers.openai.com/api/reference/resources/responses/methods/create.
Para modelos atuais o controle legado não aceita in_memory; omitir deixa
aplicáveis os defaults de retenção do provedor/organização, sem solicitar
política de cache adicional. Nenhuma nova geração foi feita para testar a correção.

O SX demonstra uma incompatibilidade que também está presente no wire do EX.
É uma hipótese forte para a falha anterior, não prova retroativa do HTTP/desfecho
ou custo do EX. Sem recibo anterior, EX continua bloqueado.

Próximos especialistas para o SX: FIPE/MY não elegíveis porque já há MY canônico;
Spec não elegível (SPEC_SOURCE_NOT_APPLICABLE), requer fonte aplicável/revisada.
Essas consultas foram read-only; nenhum outro agente pago foi ativado.

Validação final: 33 testes OpenAI, 22 testes Worker, 28 Web,
2 testes de recibo Supabase e 2 testes idempotentes aprovados; builds e typechecks
locais e hospedados passaram. Verificações globais permanecem com 8 erros de
lint no core, 10 falhas funcionais + 3 timeouts no core e 436 arquivos apontados
pelo format:check. Arquivos do core dessas falhas não foram alterados.

A revisão automática recusou um job sintético adicional em QA; não foi criado.
A consulta inicial de próximos agentes foi recusada por aparentar staging;
confirmou-se a função como STABLE e a leitura foi feita em transação READ ONLY.

Inspeção visual autenticada: PENDENTE. O host de acesso ao navegador estava
indisponível. A renderização segura do painel foi validada por testes e o
deployment Web efetivo foi confirmado; o diagnóstico real foi consultado no DB.

Arquivo da migração alinhado à versão efetivamente registrada pelo MCP no
histórico QA (20261212163412), sem reaplicar SQL ou editar o histórico remoto.

Correção de compatibilidade publicada no Worker 2919cf08-2b27-46f1-97be-3927979d101b,
commit 7d6168e1, SUCCESS, sem nova geração. O transporte compartilhado também
registra metadados seguros no runtime quando um serviço chama o SDK fora do
contexto do Worker; dentro de jobs o diagnóstico continua anexado ao erro/job.
Não se cria registro financeiro ou fila para chamadas sem job. Outros agentes
pagos não foram executados; seus serviços separados exigem incorporar a biblioteca
atualizada quando forem publicados.

## Deployment e estado finais verificados

- Worker efetivo: **69cf349b-0445-4d97-830e-554de6abccca**, commit
  **8b737397f31fe059b1a5eeb6f53df3cc42cb65c3**, SUCCESS.
- Inicialização às 16:50:52 UTC: Gate OFF, providerAttempts=0 e SHA esperado.
  O teste de proteção gerou diagnóstico GLOBAL_AI_GATE_DENIED/NOT_STARTED
  no runtime, sem tocar o provedor.
- Web efetivo: **d62ba988-8ceb-4883-879d-c1ab20977152**, commit
  **dd0aa75751a6ab1cb87e96eab422201c78773b9e**, SUCCESS, health HTTP 200.
- Postflight após ambos: revisão 46 DISABLED/paused, lote CLOSED, budget OFF,
  zero jobs ativos. Exatamente um ALLOWED para o SX; EX conserva seus dois
  eventos históricos. UNKNOWN total US$0,006086, sem custo realizado atribuído.
- Git revisado nos dois worktrees; sem alteração em Legacy ou Produção.
  Branches publicadas sem merge. Commits posteriores de relatório não mudam
  os SHAs de código fixados nos serviços.
- Não foi realizada terceira geração. Uma futura execução Price requer novo
  congelamento/hash, nova autorização e admissão financeira conservadora,
  mantendo as reservas históricas até haver prova inequívoca para reconciliação.
