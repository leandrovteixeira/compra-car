# Fechamento da Sprint 28A

## Testes pendentes

O PostgreSQL QA, em transações revertidas, validou a composição das três
migrações, a permissão sem criação de reserva, a admissão de uma fixture,
o vínculo job/reserva/hash, o bloqueio de repetição, a pausa e a
conciliação sintética. Foram exercitados separadamente os limites por
tipo/dia, global/dia e global/mês. O teste de calendário confirmou que
21h de 31/dez em UTC−3 é 00h UTC de 1/jan e que um UNKNOWN conserva
exposição no RPC. Uma fixture com as mesmas expressões de agregação,
observada nos dois lados da fronteira, retornou US$ 1,20 antes e
US$ 0,50 depois. Os US$ 0,20 UNKNOWN atravessaram ambas as janelas.
Não houve avanço artificial do relógio no RPC integrado.

Baseline `ff5b852a0ccf0af25e2a6a9e277a437c8e862655` e trabalho atual
compartilham o mesmo conteúdo em packages/core. Duas rodadas Node 22,
Vitest threads, maxWorkers=1, reporter JSON, retornaram 1.572 aprovados
e as mesmas 10 falhas. As três falhas adicionais de mapeamento
comercial não ocorreram sob essa configuração. Isso é compatível
com sensibilidade a carga, mas não confirma a causa individual.

PostgreSQL 17.12 descartável executou três sessões reais. Três agentes
disputaram US$ 0,50 de saldo e apenas um reservou. Com saldo disponível,
o limite por marca admitiu um de três. A repetição simultânea do job
foi bloqueada sem duplicação. O RPC também passou com reservas
datadas antes das fronteiras UTC, UNKNOWN retido e reversão de
reserva, saldo e evento após falha. Opt-in desligado manteve a
reserva legada de US$ 2. RLS e permissões foram verificadas.

## Quiescência externa

QA retornou 0 jobs QUEUED/RUNNING, 0 reservas PENDING e 12 UNKNOWN,
com exposição de US$ 18,440742. O Supabase não listou jobs em pg_cron.
Isso não demonstra quiescência externa. Railway QA:

| Serviço | Capacidade observada |
| --- | --- |
| agent-worker | Processo contínuo de claim |
| watcher-ai-worker | `*/5 * * * *`, executa automação IA em modo once |
| watcher-consumer | `*/5 * * * *`, consome a fila do Watcher |
| watcher-scheduler | `0 11,23 * * *` |
| web | Disponibiliza caminhos de lançamento existentes |

O inventário local de GitHub Actions encontrou dispatch manual e
triggers por push. O workflow cc-research-runner-pilot tem caminho
`--live` sob dispatch explícito. CLIs diretos continuam possíveis.
Para o corte, é necessário desabilitar temporariamente as origens
pagas de QA sob autorização e confirmar que não há operações em voo.

## Preflight das migrações

Conferir no histórico remoto os registros 20261208145005 (ledger por
job), 20261208150238 (#34) e 20261208170247 (#35). Não reaplicá-los.
Aplicar as três seguintes juntas, com QA opt-in desligado:

| Ordem | Arquivo | SHA-256 |
| --- | --- | --- |
| 1 | 20261208181000_qa_s28_budget_control.sql | E1EDA89EE16C2C81BE052839AD389B744E9EFA49A7BC5FDC8CA85789FFE446FC |
| 2 | 20261208183000_qa_s28_execution_policies.sql | C9A43AF33C07E2841AC7BB62540DD2DA098CB896883824FD2E7D44CFE234B7F8 |
| 3 | 20261208184500_qa_s28_financial_baseline.sql | 88B1F61464B1F83EFC3F1AEBD4DABDD5C4016BEDF9FF33253781B846D637C4AB |

Antes do commit, um erro exige ROLLBACK do conjunto. Após o commit,
o rollback operacional desliga o opt-in e mantém as tabelas de
auditoria. Restaurar a view anterior exige a definição exata do #35
e revisão separada. Não apagar um corte ou histórico já registrado.

## Contagem e sequência de homologação

Executar somente após as autorizações indicadas. Os identificadores
abaixo são parâmetros a preencher com dados conferidos em QA.

1. Conferir hashes via `Get-FileHash -Algorithm SHA256` nos três
   arquivos. Em conexão exclusiva QA, verificar projeto
   `shfsjyjxmgwnlexmdkcs` e executar com `psql -X -v ON_ERROR_STOP=1
   --single-transaction -f supabase/migrations/20261208181000_qa_s28_budget_control.sql
   -f supabase/migrations/20261208183000_qa_s28_execution_policies.sql
   -f supabase/migrations/20261208184500_qa_s28_financial_baseline.sql`.
   Registrar a aplicação pela ferramenta de migração adotada no QA
   ou reconciliar o histórico antes de qualquer execução posterior.
2. Pausar origens pagas, comprovar quiescência e executar
   `select public.qa_s28_baseline_preflight();`. Com autorização do
   corte, executar `select public.qa_s28_record_baseline(:cut_key,
   :revision,:fingerprint,:actor,:reason,true);`.
3. Preparar a requisição pelo adaptador Price, congelar o JSON e
   registrar SHA-256. Extrair somente modelo, instructions, input e
   text/schema da cópia congelada para o arquivo de contagem.
   Após autorização específica, executar uma única chamada
   `POST https://api.openai.com/v1/responses/input_tokens` com esse
   corpo e credencial QA em memória. Guardar contagem e hash, sem
   registrar credencial. Limites: 16.666 tokens brutos, 20.000 com
   margem, 1.100 de saída total e teto condicional de US$ 0,02264.
4. Validar saldo, política sombra e um único job de Price compacto
   marcado supervisedPrice. Ainda com o worker quiescente, executar
   `select public.qa_s28_permit_price(:job,:revision,:actor,:reason);`
   somente após autorização da geração. Confirmar que o worker usa
   a mesma requisição medida antes de permitir o claim.
5. Após a execução, executar
   `select public.qa_s28_pause_admissions(:revision,:actor,:reason);`
   e conferir job, reserva, hash, telemetria e UNKNOWN se aplicável.

A contagem oficial segue pendente. A partir de scripts/agents:

```powershell
pnpm exec tsx price-compact-preflight.ts freeze inputs.json frozen.json
# Somente após autorização específica e com ambiente QA confirmado.
$env:QA_PRICE_COUNT_AUTHORIZED = '1'
pnpm exec tsx price-compact-preflight.ts count frozen.json receipt.json <sha256>
Remove-Item Env:QA_PRICE_COUNT_AUTHORIZED
```

Inputs contém candidates, targets e connector do caso. O job deve
incluir expectedRequestHash igual ao hash aprovado. O adaptador
reconstrói com o mesmo builder e bloqueia divergência antes da
contagem, e o RPC verifica novamente o hash. O recibo exclusivo
impede repetição pelo mesmo caminho após envio incerto.

**Migrações: instaladas em QA em 2026-12-08.** O batch autorizado
aplicou os três arquivos e registrou as versões exatas na mesma
transação. O postflight antes do commit comparou as impressões
digitais de reservas, jobs e pg_cron, e os grants da view anterior.
Uma nova sessão verificou os hashes do SQL registrado, sete tabelas
com RLS, nove RPCs restritos, revisão 1 DISABLED/pausada e opt-in
ausente no Railway. As 12 reservas UNKNOWN (US$ 18,440742)
permaneceram intactas. Zero cortes, permissões ou autorizações.

O lock explícito de pg_cron não era permitido pelo papel do conector.
O batch aprovado manteve a comparação antes/depois sem lock nessa
tabela. A releitura independente confirmou zero jobs em pg_cron.

**Corte: NO-GO.** A quiescência externa não foi demonstrada. Obter
autorização, suspender origens pagas e verificar o drain e o fingerprint.

**Execução paga: NO-GO.** Quiescência não comprovada, contador ainda
sem autorização e corte não realizado.

