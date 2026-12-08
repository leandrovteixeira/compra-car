# ADR — Admissão financeira QA na Sprint 28A

**Status:** implementação local, desativada por padrão.

## Auditoria e gaps

| Contrato | Verificação | Dependência |
| --- | --- | --- |
| PR #34 | Draft `61fb3351`. Histórico QA `20261208150238` | Reutilizar evidência e revisão. Sem baixa automática de UNKNOWN |
| PR #35 | Draft `9720a9c0`. Histórico QA `20261208170247` | Coletor manual integrado localmente. Validar chave administrativa, mapeamento e custos ao vivo |
| Branch de integração | Base local `ff5b852a`. Admissão por job em QA desde `20261208145005` | RPC existente mantém compatibilidade |
| Brand, MMV, MY pago, Spec e Price | Worker usa a função compartilhada. FIPE mantém fornecedor e limite próprios | Validar reservas máximas por caminho e execução real autorizada |
| Flight Control | Já lê snapshots por agente | Visualização global e ações de exceção ficam para 28C |
| Fila | `agent_jobs` fornece o id, status, marca, mercado e tipo | Reavaliação automática, prioridades e recuperação de leases ficam para 28B |

O custo do PR #35 é agregado. A evidência do PR #34 tem escopo de reserva.
Não somar os dois no saldo de admissão. As associações de autoridade,
isolamento do projeto OpenAI, cobertura temporal e proveniência dos
overages continuam requisitos para usar uma fonte agregada no controle
financeiro. Migrações registradas em QA não devem ser reaplicadas.

## Decisão

Serializar admissões na linha de política, reusar o lock de job e o ledger
existente e guardar o motivo de bloqueio. O novo contrato aplica US$ 100
mensais, US$ 3 diários e US$ 1 por agente ao dia em UTC. A exposição incerta
continua nas duas janelas e os limites individuais continuam exigíveis.
Os slots de concorrência são independentes do dinheiro reservado.

A carga usa o valor solicitado integralmente. Não diminuir reservas
automaticamente para caber no saldo. Os maiores valores históricos
liquidados por agente, incluindo estimativas rotuladas como liquidação
no legado, foram Brand 0,080000; MMV 0,491530; MY 0,063052;
Spec 0,044707; Price 0,137758 USD. Isso orienta testes de capacidade,
mas não comprova um teto por tentativa. Os caminhos que solicitam US$ 2
permanecem inelegíveis no teto diário de US$ 1 até que limites de chamadas,
tokens, pesquisas e retries fundamentem um limite máximo menor.

Ao fechar um job sem confirmação, manter a reserva. O contrato de
evidência existente é o caminho de resolução. O valor confirmado acima
do reservado permanece uma exceção financeira e não é liquidado pelo
RPC legado. A 28A.2 acrescenta armazenamento de evidência de overage
e inclui o maior valor na exposição sem alterar a reserva original.
O fluxo operacional de atestação ainda precisa de validação.

## Operação e reversão

O worker só usa o contrato novo com `QA_S28_BUDGET_CONTROL=1`. A política
também inicia desabilitada. Não habilitar nesse marco. O contrato de
planejamento não tem consumidor e não envia catálogos completos à IA.

Se for necessário retirar a integração, desligar o gate do worker sem
remover tabelas ou registros. Não agendar o coletor nesta fase. A coleta
manual pode fazer replay de dias UTC encerrados. Dia encerrado no relógio
não garante faturamento definitivamente consolidado.

**NO-GO** para ativação. Além do teto conservador e dos recibos históricos
incertos, permanecem pendentes cobertura de concorrência do contrato novo,
overages, reavaliação da fila e verificação do coletor com credenciais QA.
