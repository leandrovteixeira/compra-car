# Sprint 28E · Homologação final de QA

14/12/2026 · America/Sao_Paulo · [Flight Control](https://compra-carqa.up.railway.app/admin/agents/flight-control?area=policies)

A janela real e o despacho passaram. A recuperação exigiu reconciliação operacional e pausa.
A reinicialização autônoma em SUPERVISED com Gate fechado continua pendente.

## Políticas

A tabela usa os mesmos controles, ações, valores e tratamento de falha. Os cinco cabeçalhos
são únicos e os controles mantêm nomes acessíveis por agente. As capturas abaixo mostram
o componente renderizado localmente no Chromium com a fonte e o CSS do aplicativo,
os oito agentes e a linha Ford da revisão 381. Nenhum login administrativo foi usado.
Em 390 e 1280 px, as larguras medidas coincidiram nas oito linhas e no cabeçalho.
Em larguras menores que a mínima da tabela, a rolagem fica dentro da matriz.

[Desktop, 1280 px](evidence/s28e/policies-1280.png) · [Celular, 390 px](evidence/s28e/policies-390.png)

## Janela observada

O histórico da UX mostra a frequência na revisão 378, a hora na 379, a habilitação da
Ford na 380 e a liberação global na 381. A operação já estava configurada quando começou
a homologação. Apenas Ford e Brand Connector estavam ativos. A frequência era 1x/dia,
às 12h, com Auto run desligado, modo SUPERVISED global e da marca, pausa desligada
e Gate fechado. Nenhum disparo manual, avanço de relógio ou alteração da agenda.

| Hora local | Registro |
| --- | --- |
| 11h58min55s | Fila vazia, janela prevista para 12h e política determinística elegível |
| 12h00min00,722s | Banco avaliou a janela, criou e admitiu o job Ford. Próxima janela calculada para 15/12 às 12h |
| 12h00min14s | Job RUNNING com resultado e recibos preservados |
| 12h00min24s | Saída 143 do processo durante o restart |
| 12h00min38s | Job ainda RUNNING após a liberação do bloqueio de teste |
| 12h02min17s | Reconciliação vinculou o resultado já persistido e concluiu o job |
| 12h02min40s | Verificação inicial do Worker passou com zero tentativas no provedor e o loop voltou |

O banco usa o horário de início da transação para a janela e a admissão.
Os horários de emissão dos logs Railway podem ser posteriores.

### Admissão

O modo global permite DISABLED, SHADOW, SUPERVISED e AUTONOMOUS. WATCH é um modo
de marca. O teste comparou as duas configurações de marca na função real de política,
com cópias em memória da revisão 381. Ambas permitiram avaliar o transporte determinístico.
Para o caminho pago, WATCH devolveu WATCH_DETERMINISTIC_ONLY. SUPERVISED permitiu
prosseguir para as verificações de dependência e finanças. O Gate permaneceu fechado.

### Interrupção e reconciliação

- Job `88c5a00c-ac10-4dd8-a4a0-9dc4c2943aa4` do configurador oficial Ford
- Run `1eb3eb85-31ba-4d55-9593-393c163b9446`
- Snapshot `13c76445-a27a-4988-bf7e-f304f0ef76d1`

A injeção de falha manteve um bloqueio de linha por 32 segundos somente no job
RUNNING após a gravação do pacote. A conclusão e o registro de falha encontraram
o bloqueio antes do encerramento do processo. O teste cobre o intervalo entre
persistência e confirmação do job. Não simula queda antes de receber a fonte.

O primeiro restart recusou a inicialização. O preflight exige a resposta literal
OFF. A função de admissão retornou AUTHORIZATION_REQUIRED seis vezes sob a
revisão 381. A pausa restaurada produziu OFF. Nenhuma regra de proteção foi
afrouxada. PENDENTE tratar respostas negativas diferentes de OFF com validação
independente do estado financeiro antes de homologar restart autônomo.

Com o Worker parado e a operação pausada, a reconciliação verificou a posse do job,
marca, agente, run concluído, pacote, recibos, snapshot, URL, hash da fonte e ausência
de reservas. A operação registrada em `s28Planner.recoveryHistory` usou
`complete_agent_job` sem reenfileirar ou repetir a leitura. Contagem final de um job,
um run, um snapshot, seis versões verificadas e zero novos findings. Os hashes dos
recibos e do pacote permaneceram iguais.

[Logs sanitizados e recibos UTC](evidence/s28e/qa-receipt.json)

## Encerramento

Revisão 382 com os perfis da última revisão pausada 380. Modo DISABLED, pausa ligada,
Ford e Brand Connector configurados ON, agenda de 12h preservada, Auto run e Gate OFF.
O relógio deixa de indicar próxima execução durante a pausa. Zero jobs ativos, zero
chamadas pagas, 100 eventos de uso e 63 reservas com o mesmo hash. Limites preservados
de US$ 10/mês, US$ 1/dia, US$ 0,50 por agente/dia e uma vaga global.

O projeto Railway é Compra Car QA, cujo ambiente interno se chama production.
O projeto Compra Car Production e Legacy foram preservados.

## Publicação e testes

- Web `cc40b2f9` no deployment `64257669-3253-4b96-948b-4da17385bec9` e Worker
  `745c0417` no deployment `1bdb9d1b-2ab5-468c-bd77-36663216554a` com status SUCCESS.
- Os sete testes focados passaram. Lint e formatação passaram nos arquivos alterados
  da matriz. Typecheck e build passaram. O Railway aprovou os testes do deploy.
- A execução geral ainda falhou no lint de core, em sete testes de core
  (1115 passaram) e no format:check (863 arquivos). Não houve edição em massa.
