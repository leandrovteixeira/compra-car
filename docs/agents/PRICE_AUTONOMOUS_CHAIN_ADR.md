# Price: investigação automática no Flight QA

Decisão de 28/12/2026: separar admissão de investigação de publicação. O caminho
normal usa o provider `flight-paid` do Worker existente, com o preflight,
reserva atômica, Gate por hash, checkpoint e settlement existentes. Não há novo
Worker, endpoint, job manual ou permissão de lote. Os permits compact-match
legados permanecem limitados a seu escopo original; nenhum é ampliado.

Antes de gastar, procurar preço determinístico em painel oficial com vínculo
exato de versão e MY. Ofertas anunciadas pela fabricante são elegíveis com
vigência e condições preservadas. Ambiguidade de versão, MY, parcelas ou preço
inicial impede confirmação. Uma descoberta gera revisão, nunca publicação.

Na ausência de extração determinística, preparar pedido limitado às capturas
oficiais atuais, 8192 bytes incluindo margem e 800 tokens de saída, sem tools.
Usar a precificação conservadora já integrada ao Flight para o máximo reservado.
O modelo pode reconhecer insuficiência; isso é um resultado de investigação,
sem fabricação de finding ou de preço. Uma fonte ausente produz bloqueio local.

A nova projeção interna `qa_price_chain_state`, protegida por RLS e sem acesso
de clientes, registra bloqueios de fonte/orçamento e recibos. O histórico
financeiro e de execução continua nas tabelas existentes. Deduplicação semântica
exclui timestamps/IDs de captura e metadados alheios ao preço. Nova evidência
reabre a investigação; repetir evidência enviada não faz outra chamada paga,
inclusive após timeout/UNKNOWN. Falhas comprovadamente não enviadas podem ser
reavaliadas após uma hora. Orçamento negado é reavaliado pelo poll normal após
um minuto. Cada marca examina no máximo quatro produtos por passagem; estados
bloqueados também avançam o cursor. Backoff de uma hora cede a novas fontes,
readiness e janelas. Conteúdo semântico completo identifica mudanças mesmo
fora do trecho enviado ao modelo, preservando o limite de payload.

Os cinco brands disputam um único slot global; a marca menos recentemente
avaliada tem precedência. Spec não é dependência de Price. Preservados Gate,
USD 0,10/dia, USD 10/mês, limite do agente, UNKNOWN, atribuição real, Flight 696,
autoRun e quatro janelas. Production e Legacy fora do escopo.

Rollback comportamental em `scripts/staging/price-autonomous-chain-rollback.sql`:
restaura definições anteriores, sem apagar histórico ou alterar política.
Esperar settlement de qualquer job em execução antes do rollback.
