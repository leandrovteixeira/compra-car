# Sprint 28 — controles individuais e aceite FIPE

## Configuração dos agentes

Políticas apresenta oito switches com o estado efetivo da revisão. A edição exige a flag QA_FLIGHT_AGENT_CONTROLS_WRITES e o contrato 28C de sessão Admin/Master, confirmação, justificativa e revisão esperada. Alterar apenas o switch não dispara trabalho. O RPC qa_s28_edit_agent_control grava agentControls e agentControlChange em profiles, no histórico existente. O registro inclui autor, revisão anterior e valores anterior/novo. Uma atualização idêntica retorna a revisão vigente. Uma revisão antiga é rejeitada. Na ausência de configuração individual, a política herda o comportamento legado.

Planner e Flight Control apresentam bloqueio individual, além das dependências. O materializador revalida o switch dentro da transação. A fila existente protege inserção, reingresso e claim. Desligar um agente conserva seus jobs em QUEUED até nova autorização de início ou cancelamento explícito em operação autorizada sobre a fila existente. RUNNING não sofre cancelamento implícito. O trabalho determinístico já iniciado pode concluir; o próximo envio pago passa novamente pelo Global AI Gate, que também aplica o controle individual. Budget Control e as autorizações existentes continuam exigidos.

O Watcher usa seus leases e RPCs existentes e verifica o controle antes de enfileirar ou claimar. O NG não possui job na fila atual. A checagem cobre o ponto de entrada operacional e o caminho legado de visão em QA sem admissão 28A fica fechado. Execução offline recebe apenas fixtures locais. Uma futura autorização paga de NG exige integrar o recibo 28A ao fluxo existente.

## Primeiro FIPE

Preflight somente leitura em QA confirmou revisão 10 SHADOW pausada, admissão paga desligada e zero jobs ativos. Ford Ranger XL 2.0 CD Diesel 4x4 AT, MMV `aed6c54b-8a76-43cf-8bdd-56920ccda847`, está ELIGIBLE sem review obrigatório e sem execução FIPE prévia. Evidência observada `fc169dc869f9ed38a42b24a8b946532b`.

O contrato local aceita uma autorização Admin/Master com referência de uso único, revisão esperada, MMV, evidência e justificativa. O piloto exige DISABLED sem pausa, admissão paga false, fila sem jobs ativos, FIPE habilitado e um slot. O gate de envio permanece OFF em DISABLED. O materializador existente admite apenas o recibo vinculado a essa revisão e fixa allowMyFallback=false. Claim e Worker revalidam a autorização; revisão posterior a invalida. Uma chave única evita duplicação inclusive após conclusão. Não há controle de execução do piloto na Web.

Antes da execução real, aplicar os contratos e repetir o preflight sobre QA, obter a autorização operacional individual, manter os gatilhos pagos isolados e confirmar a identidade do Admin. Alterar somente a pausa para abrir o ciclo determinístico. Registrar autorização, materializar um job e acompanhar claim, run, candidatos, evidência, revisão e replanejamento. Encerrar com pausa ativa e preservar a revisão da autorização. O código FIPE implementado registra candidatos e histórico de avaliações; o procedimento de staging vigente escreve runs, findings e evidências, destinados à revisão humana. A execução real do endpoint FIPE permanece pendente.

## Deploy e recuperação

1. Conferir o SHA da migration, as assinaturas e ACLs atuais de QA, a versão do materializador/claim do Worker e os contratos de Watcher e NG. Capturar revisão, jobs, reservas e marco zero.
2. Aplicar a migration transacionalmente apenas em QA com pós-verificação de grants, triggers e snapshots. A instalação não grava uma revisão nem materializa jobs.
3. Validar Web com os switches em leitura, Worker e CLI de NG compatíveis, e o planner com snapshot do QA. Habilitar apenas a flag de edição após homologar a sessão. Qualquer teste de toggle em QA exige autorização operacional própria.
4. Em caso de falha, fechar a flag de edição, manter o gate OFF e expirar qualquer autorização FIPE por nova revisão pausada. Restaurar a configuração auditada, preservar o histórico e validar a conclusão segura dos jobs em execução.
