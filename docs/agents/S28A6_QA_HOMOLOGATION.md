# 28A.6 — Homologação financeira QA

## Migrações

O histórico remoto registra o ledger de jobs em 20261208145005,
o contrato do PR #34 em 20261208150238 e o ledger OpenAI do PR #35
em 20261208170247. Não reaplicar esses objetos. A composição foi
carregada no PostgreSQL QA e revertida. Ordem das pendentes locais:

1. 20261208181000_qa_s28_budget_control.sql
2. 20261208183000_qa_s28_execution_policies.sql
3. 20261208184500_qa_s28_financial_baseline.sql

Aplicar em conjunto, com o worker opt-in desligado. O primeiro RPC
referencia tabelas definidas pelas migrações seguintes em runtime.
Os PRs #34 e #35 oferecem evidência por reserva e custo por chave,
respectivamente. A view de estimativa por job é a superfície
substituída pela integração. O agregado continua separado do saldo.

## Teste integrado

Em rollback, o PostgreSQL confirmou o inventário esperado, a permissão
sem reserva, a admissão de fixture Price, a ligação job/reserva/hash,
duplicação bloqueada, retenção UNKNOWN, pausa que invalida a revisão,
e conciliação sintética. Um segundo teste isolou os tetos por tipo/dia,
global/dia e global/mês. A fixture não gerou chamadas ao provedor.
A concorrência com duas sessões do contrato novo e a virada UTC
permanecem sem validação nesta rodada.

## Checklist operacional para uma execução

1. Autorizar e aplicar o conjunto exato das três migrações em QA.
   Conferir grants e contratos de leitura no backend com opt-in desligado.
2. Manter a revisão pausada, comprovar quiescência de workers, CLIs
   e chamadas externas e exportar inventário, telemetria e custos.
   Conferir 12 UNKNOWN, US$ 18,440742 e fingerprint.
3. Autorizar separadamente o corte. Conferir revisão e fingerprint,
   executar uma vez e verificar a preservação do ledger histórico.
4. Confirmar em QA o modelo, a tarifa e o custo da operação de contagem.
   Obter autorização se gratuidade não for comprovada. Contar modelo,
   instruções, payload e schema pelo endpoint oficial. Registrar hash,
   contagem bruta até 16.666, até 20.000 com margem e saída total até
   1.100. O máximo condicional é US$ 0,02264.
5. Validar concorrência e virada UTC em ambiente descartável, confirmar
   saldo individual e global e aprovar explicitamente a geração paga.
6. Com worker quiescente, preparar o job Price compacto marcado,
   conceder permit para esse job na revisão vigente e liberar somente
   a execução supervisionada. Validar duração, hash, reserva, tokens,
   estado da execução e revisão antes de encerrar.
7. Pausar novas admissões após o teste. Preservar UNKNOWN se não há
   confirmação atribuível. Nenhum retry após possível envio.

**NO-GO** enquanto o contador real, a quiescência externa, o corte
autorizado e os testes financeiros restantes estiverem pendentes.
