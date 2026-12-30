# Sprint 28 — aceite final em QA

## Escopo e arquitetura

Política 701 preservada integralmente, hash c704e2d3a7b96dcb102e15304db660e8: SUPERVISED, Watcher ON, autoRun OFF, quatro janelas locais, Generation Classifier OFF, cinco marcas ON/Ford OFF, US$0,10/dia, US$10/mês, concorrência global um. Nenhum reset de catálogo, histórico ou finanças. Production e Legacy intocados.

Watcher passa a usar o caminho flight-paid do agent-worker existente: texto limitado, snapshot gpt-4.1-mini-2025-04-14, uma chamada sem ferramentas, 800 tokens de saída, teto conservador por bytes e reserva máxima US$0,005. A projeção técnica preenche somente o limite Watcher antes ausente; não grava nem amplia valores explícitos da política. Reserva, autorização por hash, gate, custo medido, UNKNOWN, checkpoint e settlement são os já existentes. O orçamento do agente também é verificado antes de admitir. Credencial Watcher isolada é referenciada entre serviços Railway sem ler ou copiar seu valor. O antigo serviço de IA e o claim financeiro legado continuam inativos; não há nova rota de dispatch nem Worker separado.

Preços do modelo conferidos na [documentação oficial](https://developers.openai.com/api/docs/models/gpt-4.1-mini): US$0,40 entrada, US$0,10 entrada em cache e US$1,60 saída por milhão de tokens. Reutiliza-se o snapshot e o contabilizador já utilizados no Flight Control. O teto conta bytes do wire mais margem como limite superior de tokens; o settlement usa usage real. Nenhuma promoção de modelo ou fornecedor durante falhas.

O claim de RSS permanece independente de autorização financeira de IA, mas compartilha a exclusão global. A fila RSS autorizada tem prioridade; o Consumer existente drena até quatro jobs por cron, refazendo o claim a cada item. Frequência 4x/dia e cron de polling não são alterados. Janelas antigas são processadas com recibos próprios; RSS atual não prova reconstrução histórica.

Notícias geram somente observações com trechos literais. País BR não é inferido da origem editorial. Campos desconhecidos são descartados, rumores/identidades incertas não criam identidades, e cada fingerprint é recomputado antes do pedido. Todos os 381 fingerprints históricos coincidiram com o contrato core. NEW_MODEL/NEW_VERSION/MARKET_ENTRY podem acionar investigação oficial sem aprovação por job; o job de IA não é confundido com a investigação de fonte já feita. Cada rechecagem é limitada a três URLs registradas, priorizando o modelo e o media center. Canonicalização, MY, preço e publicação mantêm seus gates.

## Reconciliação dos produtos

Os 52 produtos possuem diagnóstico para MM, MMV, FIPE, MY, Price e Spec: 312 etapas com agente responsável, motivo atual, condição de recuperação, próxima avaliação e caminho manual existente. Uma atualização por poll, sem publicar ou gerar findings artificiais. Decisões acionáveis são consultadas pelo contrato ao vivo; um job de marca não é contado como sucesso por produto. Specs parciais permanecem parciais.

Baseline: 52 ativos; oito sem MMV; 26 MMVs sem FIPE; 35 sem MY total (27 entre os vinculados); 20 sem preço publicado/21 sem vigente; 46 sem registro Spec, quatro registros confirmados parciais e dois pendentes. A matriz final será calculada por diferença de fatos, não por volume de jobs.

## Validação antes da janela

SQL transacional com rollback passou: admissão somente em janela, política imutável, reserva atômica e única, hash adulterado recusado, único send autorizado, concorrência RSS/IA, uso medido conciliado, settlement idempotente, ausência de replay pago da mesma revisão, exposição UNKNOWN preservada e bloqueio de orçamento. Não é recibo operacional de execução externa.

Testes dirigidos do executor, isolamento de credenciais e drain passaram. Os 36 guardas do Worker passaram; typecheck global nove pacotes e build passaram. Lint global tem sete erros preexistentes; teste global 11 falhas fora do escopo; format global 401 arquivos pendentes. Lint dirigido e formatação dos novos arquivos são verificados separadamente. Nenhuma dessas falhas é omitida como se o monorepo estivesse verde.

Migrations QA: 20261230201314 (integração), 20261230201509 (fingerprint), 20261230202053 (responsabilidade das lacunas), 20261230202732 (mercado literal/handoff), 20261230203342 (recuperação limitada da fila). Rollback restaura funções guardadas por hash, preserva tabelas/colunas aditivas e todas as linhas financeiras e operacionais; exige drenagem de WATCHER RUNNING antes de restaurar o binário anterior.

## Janela natural de 30/12 às 18h BRT

PENDENTE de observação: não disparar Scheduler, Consumer, agentes ou jobs pagos manualmente. Coletar recibos naturais a partir de 21:00 UTC e comparar com snapshots anteriores. Separar ingestão, análise, observação, finding, decisão e vínculo efetivamente aplicado. O parecer de aceite depende desses recibos; os testes sintéticos não o substituem.
Complementos QA: 20261230204855 distingue rejeição de evidência de ausência verificada, mantendo INVESTIGANDO e sem replay pago; 20261230205135 permite ao Scheduler avançar o relógio compartilhado do Flight Control quando o Worker não estiver disponível, sem dispatch de IA. Teste real com rollback também cobre checkpoint repetido, prioridade RSS e abstinência por evidência rejeitada. O contrato AgentType do core agora inclui WATCHER e FIPE; a suíte Agent Platform passou em 39 testes. Nova execução global: 1698 testes passaram, dez falhas preexistentes permaneceram, typecheck nove pacotes e build passaram.
