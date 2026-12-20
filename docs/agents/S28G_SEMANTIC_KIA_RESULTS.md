# Sprint 28G — handoff semântico e Kia em QA

20/12/2026. Branch isolada `feat/s28g-worker`. Production, Legacy e as
alterações preexistentes da pasta principal foram preservados.

## Resultado

A evidência oficial Niro percorreu automaticamente Source Monitor → Brand →
MMV → FIPE EX e FIPE SX PRESTIGE, pela fila e pelo DAG existentes. Cinco jobs
reais concluíram, sem início manual dos agentes e sem inferência paga.
Duas identidades canônicas foram reutilizadas. O limite legítimo observado
são três candidatos FIPE sujeitos à revisão existente e MY/Spec/Price OFF.

[Antes](S28G_KIA_BEFORE.json), [depois](S28G_KIA_AFTER.json),
[eventos e hashes](S28G_EVENT_DESTINATIONS.json) e
[ADR](../architecture/decisions/ADR-028G-SEMANTIC-SOURCE-HANDOFF.md).

## Política efetiva

Revisão 650, SUPERVISED, não pausada; Kia permanece ON desde a ativação UX
às 17:20:14 BRT. Concorrência global/marca 1; tetos mensal US$10,
diário US$0,10 e agente/dia US$0,10. Brand/MMV/FIPE ON, autoRun habilitado
com duas execuções/dia. MY (PRODUCT_YEAR), Spec e Price globalmente OFF.
Watcher OFF não desabilita o Source Monitor interno do handoff.
O bootstrap considera a ativação atual, sem repetir a ativação e sem alterar
agenda, switches, Gate ou limites. Ford permanece OFF.

| Agente | Jobs reais | Resultado ou motivo de não execução |
| --- | --- | --- |
| Source Monitor | 1 | 32 fontes verificadas |
| Brand | 1 | 2 identidades literais oficiais |
| MMV | 1 | 2 MMVs exatos reutilizados; zero findings artificiais |
| FIPE | 2 | pesquisa independente por MMV |
| MY | 0 | OFF; MY2027 já canônico; revisão FIPE pendente |
| Spec | 0 | OFF e dependência/revisão pendente |
| Price | 0 | OFF e dependência/revisão pendente |

A revisão EX não impediu FIPE SX. Nenhum caminho pago foi admitido.
Habilitação Brand/FIPE não foi interpretada como autorização paga.

## Encadeamento real

Horários em UTC de 20/12/2026; subtrair três horas para BRT.
Todos COMPLETED no recibo depois.

| Agente | Job | Conclusão UTC |
| --- | --- | --- |
| SOURCE_MONITOR | `9f875906-2d51-4efb-bde9-e4dfb20b3898` | 21:25:48 |
| BRAND_CONNECTOR | `a39d8ec2-8534-45b9-85b7-24d84591260a` | 21:25:51 |
| MMV_DISCOVERY | `92fe662a-5883-4bfc-bd08-3994a1fb9244` | 21:25:55 |
| FIPE EX | `cc126d2a-0516-4aae-9512-7219e521d0a9` | 21:34 |
| FIPE SX | `4a41987f-651c-475c-8c03-b048fd3e7756` | 21:34:27 |

Evento relevante: `68425e4b-a26a-46c2-a203-4a58a6de91d6`.
Brand só o marcou CONSUMED após persistir run COMPLETED; MMV deriva desse
recibo. Cada FIPE fez 18 requests, zero retries; EX observou 5 candidatos/
11 valuations, SX 6 candidatos/11 valuations. Contadores de transporte não
representam novos vínculos ou preços canônicos.

FIPE inicialmente falhou antes do transporte por permissão 42501 de helper
puro usado na guarda. Diagnóstico READ ONLY com service_role confirmou a causa.
Quatro leitores STABLE/IMMUTABLE INVOKER receberam EXECUTE somente para
service_role, preservando a guarda financeira. A recuperação automática,
limitada a um slot, retomou os mesmos jobs sem run, candidatos ou reserva
anteriores; os recibos preservam o erro original. Corrigiu-se também alias
SQL que colidia com record PL/pgSQL. Não houve reenfileiramento manual.

## Eventos classificados por destino

| Marca | Quantidade | Classificação / destino |
| --- | --- | --- |
| Kia | 22 | BASELINE / BASELINE |
| Kia | 1 | RELEVANT / CONSUMED pelo Brand acima |
| Kia | 2 | UNKNOWN / WAITING_CONFIRMATION |
| Jeep | 22 | FIRST_OBSERVATION histórico / BASELINE |
| Jeep | 2 | CONTENT_CHANGED / UNKNOWN / BLOCKED_EVIDENCE |

As sete fontes Kia inalteradas dentre as 32 verificadas não geraram evento
novo ou trabalho downstream. Os dois eventos Kia pendentes aguardam
confirmação de estabilidade, sem consumo fictício. Os históricos Jeep
não têm corpos suficientes: nenhuma diferença ou relevância foi inventada.
Comparação com a auditoria anterior: 24 eventos Jeep e seus 96 campos de
hashes anterior/atual raw/normalizado intactos.

## Antes/depois e decisões pendentes

| Entidade Kia | Antes | Depois |
| --- | --- | --- |
| MMVs | 2 | 2 |
| Produtos ativos MY2027/PY2026 | 2 | 2 |
| Specs / selecionadas | 0 / 0 | 0 / 0 |
| Preços públicos vigentes | 0 | 0 |
| Candidatos FIPE | 0 | 3 |
| Vínculos FIPE confirmados | 0 | 0 |
| Findings | 187 | 190 |

Produtos 1233/1234 preservados. MMVs Niro EX
`14964f81-910d-4aa6-95af-1e6db5d059f7` e SX PRESTIGE
`9670764e-ea37-46e0-a24d-9d20da73d9f9` reutilizados.

Três findings FIPE_MAPPING_CANDIDATE, todos requiresReview, sem decisão fabricada:

| MMV | Código / rótulo FIPE | Finding |
| --- | --- | --- |
| EX | 018099-8 / Niro EX 1.6 GDI (Híbrido) | `57a8d57b-593b-4b26-bcb7-d6183b521edf` |
| SX | 018100-5 / Niro SX Prestige 1.6 GDI (Híbrido) | `9488fdb1-5264-45b2-a09a-2dcee581249b` |
| SX | 018102-1 / Niro SX Rio Limited Edt 1.6 GDI (Híb.) | `86f1a5fd-303a-42da-81fa-a1e96ae72b18` |

PENDENTE: decisão legítima sobre candidatos e eventual habilitação UX dos
agentes downstream. O operador não precisa iniciar agentes manualmente:
o claim reavalia fingerprints de dependências, revisões e política.
FIPE usa o created_by original para materialização downstream; isso não
concede voto humano, habilitação ou admissão financeira.

## Custos e reservas

Custo novo US$0, zero chamadas AI e zero reservas novas. Arrays de reservas
antes/depois foram comparados e são iguais. Quatro UNKNOWN intactas, soma
US$0,011152: `e385738b…` 0,003041; `631dbf2c…` 0,003045;
`29b60b68…` 0,003045; `db0e18b1…` 0,002021.
Recibo COMPLETED anterior `c4b85bcb…`: actual 0,001445/reserved 0,002313.
MMV pago permanece condicionado ao Flight Control existente.

## Provas e validação

97 testes focados passaram: core 34, Worker 38, adapters 17 e preflight 8.
Cobertura: evidência nova, edição irrelevante, fonte inalterada, isolamento,
identidade exata/propostas, idempotência, recibo congelado/restart e guardas.
ESLint e Prettier direcionados aos novos arquivos passaram.
`pnpm typecheck` passou (9 tarefas); `pnpm build` passou (Next 15.5.20).

A fixture PostgreSQL
`scripts/agents/test/s28g-semantic-orchestration-rollback.sql` passou em QA
após os patches finais: relevância/ruído/desconhecido, política OFF/ON,
fingerprint de retomada, Brand→MMV, consumo somente após run, idempotência,
slot global, lease recente, permissões e reservas inalteradas. Tudo ROLLED BACK.
Fixtures são simulação; os cinco jobs da tabela são execução real.

Worker reiniciado em QA às 21:36:20 UTC: boot/recovery IDLE e mesmos cinco jobs,
sem duplicação. Retomada de input congelado interrompido foi exercitada nos
testes; não se interrompeu uma chamada paga real.

Limitações globais: `pnpm lint` falha em arquivos não alterados
(Ford/spec/price/import types); `pnpm format:check` aponta 435 arquivos
existentes. A primeira execução de `pnpm test` foi interrompida por saturação.
A execução final `pnpm test --concurrency=1` terminou com 1615 testes aprovados/
12 falhas em 11 arquivos não alterados, interrompendo o restante do grafo Turbo.
Core com maxWorkers=2 havia terminado com 1617 aprovados/10 falhas; duas falhas
adicionais da execução global são de Domain Mapping. Outros grupos: admin
specs, contratos, Brand replay, MMV, Jeep legado, produto, Price/cache e
reconciliação. Nenhuma falha nos novos testes semânticos. Não se afirma suíte
global verde. Logs de execução em %TEMP%/s28g-final-test.log e s28g2-*.log.

Node local 24.18 difere do engine 22; build remoto usa engine do projeto.
Advisors antes/depois conservaram o baseline: RLS sem policy 124,
extensões públicas 3, definers anon 1/authenticated 7 e dois avisos Auth.
Sem novos grants públicos ou tabelas.

## Commits e deployments

Código Worker `135ed119d5aa1530fbc677db2b2cff99228a578e`.
Deploy QA `88dd7c2f-93b9-4ef7-97b4-43e5a7b86200`, SUCCESS.
Projeto Railway Compra Car QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`;
seu ambiente é chamado production, dentro do projeto QA.
Web permaneceu no deploy `2a56ffbe-4a0c-481e-832f-f684a49fc1f5`.

Migrações aplicadas no Supabase QA `shfsjyjxmgwnlexmdkcs`:
20261220212332, 20261220212514, 20261220212753, 20261220213141,
20261220213225, 20261220213354, 20261220213526 e 20261220214034.
Nomes locais alinhados ao histórico aplicado. Patches de banco e evidências
finais constam do commit de conclusão desta branch.

Scheduler anterior: `6e013db4` + docs `38f3d5e6`, deploy
`229d9caa-a3ae-44b2-bfe8-89e15edaeda8` SUCCESS.
Nenhuma nova página, fila, controle ou aprovação.
