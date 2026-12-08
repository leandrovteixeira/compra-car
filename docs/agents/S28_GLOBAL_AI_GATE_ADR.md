# ADR — Gate de novos envios OpenAI em QA

O transporte HTTP consulta o RPC de decisão antes de cada novo envio.
O RPC lê a revisão 28A, serializa com pausa/admissão e audita agente,
job, revisão, escopo e resultado. Falha de configuração, política ou
RPC bloqueia. O caminho de Produção explicitamente configurado em
outro projeto não consulta a política de QA.

| Superfície | Cobertura local | Implantação necessária |
| --- | --- | --- |
| Worker | Brand, pesquisa e adjudicação MMV, MY, Price, Spec PDF/HTML/XLS, geração visual. SDK com transporte comum e escopo do job | Branch do agent-worker QA |
| Watcher | SDK de extração de notícias e lançamentos | Branch e serviço Watcher AI QA |
| Web | Cliente oficial de uploads, Responses e extração estruturada/segmentada | Branch web QA e dependência workspace |
| Batch e pilotos | HTTP direto de research batch, GWM Spec e preflight Price. CLIs que usam adaptadores herdam o gate | Workflows e checkouts autorizados |
| Media Enrichment | Nenhum cliente OpenAI separado localizado na árvore auditada. Visão de geração está integrada | Confirmar serviços ou checkout externos antes de declarar cobertura |
| Coleta de custos | GET administrativo sem inferência permanece separado | Nenhuma mudança |
| FIPE, replays, extração determinística e scheduler/consumer | Sem envio OpenAI no caminho determinístico | Preservar |

OFF e SHADOW bloqueiam o transporte. SUPERVISED exige reserva PENDING,
permit individual, revisão e hash correspondentes e registra um único
envio de geração por job. Contagem é limitada ao Price com permit e
claim ativo. CLI avulso não herda esse escopo. AUTONOMOUS fica bloqueado
até o dispatcher autorizado existir. A gate não cancela operações já
enviadas. Recuperação/polling de trabalhos legados não foi liberada.

Para 28C, ler qa_execution_policy_revisions e qa_openai_send_decisions
pelo backend. Exibir pausa, modo, revisão e decisões. Exibir a matriz de
serviços por versão implantada. Erro de rede antes do RPC é observável
no processo, mas não cria decisão persistida.

## Deploy QA

1. Validar secret/env e URL de QA em cada serviço sem copiar valores.
   Workflows sem credencial do ledger ficam bloqueados no transporte.
2. Aplicar o RPC sob autorização, com revisão vigente DISABLED/pausada.
3. Publicar branches separadas do worker, Web e Watcher, e impedir
   dispatch pago de versões antigas durante a janela coordenada.
4. Testar zero envio em OFF com mocks ou instrumentação local.
   Verificar auditoria e preservar rotinas determinísticas.
5. Só declarar isolamento após confirmar branches, workflows,
   checkouts de operadores e ausência de operações em voo.

NO-GO para deploy imediato. Ainda é preciso homologar a composição com
o worker QA, incluindo hash exato da serialização SDK e fluxo positivo.
O comando de contagem standalone permanece bloqueado em QA sem permit.
O banco QA instalado continua sem esta migração do gate.
