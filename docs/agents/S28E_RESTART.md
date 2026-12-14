# Sprint 28E · Frequências e restart em QA

14/12/2026 · Compra Car QA. Railway chama o ambiente desse projeto de `production`.
A Web usa `0bdb36c7` (deploy `9f4c7d57-bf84-4624-84cc-e8f18a4a553a`) e o Worker usa `f6ef6c64` (deploy `739b7e1c-49b0-4b71-925b-34cf862544e5`).
A migração do Worker atualizou as funções de agenda e acrescentou a leitura da política e a confirmação de um run já persistido.

## Agenda e UX

O primeiro horário é a âncora local das 00h às 23h em America/Sao_Paulo.
O próximo horário é estritamente futuro. Manual não cria janela. Auto run continua independente e permite eventos.

| Execuções por dia | Intervalo em horas | Casos | Viradas de ano | Erros |
| --- | --- | --- | --- | --- |
| 1 | 24 | 1152 | 600 | 0 |
| 2 | 12 | 1152 | 312 | 0 |
| 3 | 8 | 1152 | 216 | 0 |
| 4 | 6 | 1152 | 168 | 0 |
| 6 | 4 | 1152 | 120 | 0 |
| 8 | 3 | 1152 | 96 | 0 |
| 12 | 2 | 1152 | 72 | 0 |
| 24 | 1 | 1152 | 48 | 0 |

Testei as 24 âncoras em 48 instantes de 31/12. Manual e frequência inválida 5 devolveram janela nula.
No QA, 54 combinações de agente e frequência foram gravadas e relidas na mesma transação. Repetir a gravação preservou a revisão. Com apenas Volkswagen habilitada, só os seis agentes esperados tinham janelas. Ao tornar as seis janelas horárias elegíveis e chamar o tick duas vezes, o segundo tick preservou a tabela inteira. O rollback descartou a simulação. O teste de restart abaixo usou admissão por evento.

Em Chromium local, o componente real com CSS do build enviou as nove opções e a hora 23h por ações simuladas em 390 e 1280 px. O acesso remoto exige login. A persistência foi testada pelas RPCs reais em separado. Não houve sessão de navegador autenticada no QA.

## Interrupção e recuperação

A revisão 448 habilitou somente Ford e Brand Connector, 6x/dia às 23h com Auto run, SUPERVISED, pausa desligada e Gate OFF. Enfileirei um evento determinístico Ford com limite de zero chamadas. Uma trava de linha de 35 segundos reteve a confirmação final após a gravação das evidências. Solicitei o restart pelo Railway enquanto o job estava RUNNING. O Worker iniciou com a mesma política e concluiu a reconciliação sozinho. O log registra falha transitória enquanto a trava estava ativa e a recuperação no mesmo processo.

- Job `e460c5ff-755f-4183-9d56-15afa0372adb`, um único claim às 14h26min12s de São Paulo.
- Run `1ef793fc-ddb2-4a76-8836-f5c9c10efbf7`, seis variantes verificadas. Um job criado, um run pelo fingerprint desde a criação, um snapshot da URL e uma associação ao run. Nenhuma reserva para o job.
- Às 14h27min13s o histórico registrou INTERRUPTED_BEFORE_ACK e REUSED_COMMITTED_RUN. O run já estava COMPLETED. A recuperação concluiu o job sem repetir o processamento.
- SHA-256 da fonte `a83bb18479f06292974b699f8afe84b72b85b193a37e1e8c3b632d94f296e1ad`. Os MD5 de comparação do bundle e dos recibos ficaram iguais antes e depois. Consulte o [registro do banco e logs UTC](evidence/s28e-frequency/restart.json).

A recuperação automática cobre o Ford Configurator determinístico com resultado já gravado e verificável. Não foi testada interrupção anterior à gravação do run. Evidência insuficiente ou política incompatível impede a confirmação e mantém o job para investigação.

## Volkswagen

Em transação revertida, habilitei Brand Connector, MMV Discovery, FIPE, Model Year, Spec e Price com Auto run, Gate OFF e concorrência 1. Watcher e Generation Classifier permaneceram desligados. O teste comprova a configuração. A execução completa depende de fontes, vínculos e elegibilidade próprios de cada agente.

| Chave | MMVs ativos BR | Produtos ativos | Specs | Produtos com preço público atual | Findings pendentes |
| --- | --- | --- | --- | --- | --- |
| VOLKSWAGEN | 0 | 0 | 0 | 0 | 26 |
| VW | 0 | 16 | 1.916 | 7 | 112 |

O Flight Control trata as duas chaves separadamente. Há 41 produtos VW ao todo, nenhum vinculado a MMV. Os 16 ativos têm specs. Findings pendentes exigem revisão, sem revisão registrada e sem caso ou com caso em espera. Antes do piloto é preciso resolver a correspondência das marcas e validar a descoberta de MMVs. O caminho de classificação literal usado no ensaio é específico da Ford.

## Estado final

Revisão 449 com perfis idênticos aos da 382, DISABLED, pausa ligada, Ford e Brand Connector habilitados na configuração, 1x/dia às 12h e Auto run desligado. Nenhuma janela agendada, nenhum job ativo. Volkswagen inativa. Gate OFF, uma negação de sonda e zero autorizações de envio na revisão 448. Os 100 registros de uso e as 63 reservas históricas permaneceram inalterados em quantidade, com o mesmo hash das reservas. Zero pendentes, US$ 0 reservado e US$ 0 incremental de inferência. Tetos de US$ 10/mês, US$ 1/dia e US$ 0,50/agente/dia.

Os testes focados passaram (23 Web e 8 preflight), assim como typecheck e build nas duas branches. As verificações globais de lint e testes falharam em core (7 testes na branch Web, 11 na do Worker). A verificação global de formatação encontrou 862 e 1.119 arquivos respectivamente. O escopo desta entrega não inclui reformatação ampla.

[Celular](evidence/s28e-frequency/policies-390.png) · [Desktop](evidence/s28e-frequency/policies-1280.png)
