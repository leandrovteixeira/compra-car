# Planner V2 — M1: core e shadow somente leitura

Implementação local da M1 autorizada após a [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md). **V1 continua sendo a única autoridade operacional. Não houve deploy, migration, gravação no banco, claim, preflight financeiro, send ou criação de finding pela M1.** Este relatório conserva o marco M1. Após sua aprovação, a M2 foi autorizada e registrada separadamente em [PLANNER_V2_M2_QA.md](PLANNER_V2_M2_QA.md), com outbox e recibos shadow em QA; M3/cutover permanecem pendentes.

## Resultado e limites

O motor calcula obrigações propostas a partir dos fatos canônicos, sem copiar estados da V1. A comparação usa observações V1 armazenadas, separadamente. Alterar artificialmente apenas os caches V1 não modifica decisões V2: há regressão específica para isso.

O shadow avaliou **147 entidades, 707 decisões/projeções e 541 obrigações propostas com chave única**. As outras 166 linhas são projeções para produtos de obrigações cujo proprietário é o MMV ou MMV_MY. Essas contagens não representam jobs, veículos enriquecidos ou obrigações persistidas.

Cada decisão aberta contém recuperação explícita. Isso comprova a completude do **contrato em memória**, não a entrega durável de eventos nem a convergência operacional de um ledger ainda inexistente. Estas continuam pendentes das fases posteriores.

Os três ajustes autorizados foram incorporados:

| Ajuste                     | Implementação M1                                                                                          | Limite preservado                                                                           |
| -------------------------- | --------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| Autoridade única           | Decisão determinística independente de caches V1; chave de obrigação e projeção separadas                 | Não existe segundo dispatcher; autoridade emitida é V1 e executionAuthorized é sempre false |
| Cobertura antes do produto | BRAND, MM, MMV, MMV_MY, PRODUCT e SOURCE_OPPORTUNITY; pesquisa Price/Spec por MM/MMV                      | Capabilities não suportadas ficam explícitas; nenhum produto fictício                       |
| Convergência sem órfãos    | Cobertura, tentativa, bloqueio, recuperação e satisfação separados; reavaliação pura a cada novo snapshot | Sem outbox/ledger nesta fase; recuperação é contrato testado, não job agendado              |

## Código e fronteiras

| Componente                                                                   | Responsabilidade                                                                              |
| ---------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| [core/planner-v2](../../packages/core/src/agents/planner-v2.ts)              | Avaliação pura, elegibilidade, prova de satisfação, retries, recuperação, dedupe e projeções  |
| [contracts/planner-v2](../../packages/contracts/src/planner-v2.ts)           | Snapshot, porta de leitura, observação V1 e relatório shadow versionados                      |
| [reader QA](../../packages/adapter-supabase/src/planner-v2-shadow-reader.ts) | SELECT estático de um único snapshot MVCC; normalização de fatos e inventário de capabilities |
| [comparador](../../packages/adapter-supabase/src/planner-v2-shadow.ts)       | Correlação V1 × V2 e classificação justificada por linha                                      |
| [CLI offline](../../scripts/agents/planner-v2-shadow-cli.ts)                 | Reproduzir o snapshot capturado e escrever recibo local, sem cliente/conexão ao banco         |

Exports dedicados: `@compra-car/core/planner-v2` e `@compra-car/adapter-supabase/planner-v2-shadow`. O leitor offline não é exportado pelo barrel padrão do adaptador nem importado pelo Web/Edge ou Worker. O pacote contracts importa somente os tipos do módulo puro, evitando carregar agentes e dependências Node no seu grafo.

Não há dependência nova, rota, serviço, alteração de UX, configuração operacional ou integração com o polling. A porta injetada oferece apenas o SELECT constante. Seu transporte deve estar vinculado ao projeto QA; o conector utilizado nesta auditoria recebeu explicitamente `shfsjyjxmgwnlexmdkcs`. O campo projectId do payload não substitui essa vinculação do transporte.

## Contratos implementados

- `PLANNER_V2_M1`: decisão proposta, sempre SHADOW/V1, persisted=false.
- `PLANNER_EVIDENCE_V1`: proveniência, autoridade, digest, verificador, escopo, objetivos, MYs e revisão de fatos validada. Não substitui verificadores de domínio.
- `PLANNER_V2_QA_READ_V1`: fotografia bruta do adapter.
- `PLANNER_V2_SNAPSHOT_V1`: entrada normalizada do motor.
- `PLANNER_V2_SHADOW_V1`: comparação e contagens.
- `PLANNER_V2_M1_RECEIPT_V1`: hash do arquivo de entrada e do SELECT utilizado pelo replay.

Cobertura usa UNKNOWN, MISSING, PARTIAL, VERIFIED, STALE, CONFLICTING e NOT_APPLICABLE. VERIFIED exige referência atual do mesmo escopo/objetivo e verificador. NOT_APPLICABLE exige fundamento e prova. Spec com denominador desconhecido não se torna completa. Contradição atual é limitada ao domínio/objetivo: uma lacuna Spec não bloqueia Price.

Satisfação exige prova canônica atual, não COMPLETED, HTTP 200, owner, valor legado isolado ou estado do finding. Um fato manual comprovado pode satisfazer cobertura sem apagar uma exposição UNKNOWN anterior: a reconciliação financeira continua explicitamente necessária.

Chave de objetivo independe de política, hora do poll e evidência. Chave de trabalho acrescenta revisão semântica; policy_version não reinicia dedupe pago. Na captura real, a tradução dos escopos semânticos legados ainda não é certificada: o adapter emite **UNMAPPED**, não usa mudanças de produto como evidência nova e mantém bloqueios de capability.

Tentativas anteriores são observadas apenas quando há vínculo armazenado exato. Um job de marca não prova trabalho em cada produto; ausência de lease verificada não vira RUNNING. São lidos no máximo os cinco jobs mais recentes por escopo armazenado. A visão financeira é UNKNOWN, nunca “saldo disponível” calculado por fora do controlador atual.

MMV mantém uma identidade comercial entre MYs. Pesquisa compartilhada e FIPE não criam obrigações duplicadas por produto/MY; cada aplicação de preço/Spec continua limitada ao seu ano. Duplicidade conflitante de entrada e projeção sem proprietário são recusadas explicitamente.

## Recibos somente leitura

Captura principal: **31/12/2026 01:43:50 UTC = 30/12/2026 22:43:50 BRT**. O SELECT inclui histórico publicado de preços, vigências e próxima tabela; a classificação de preço corrente é lida das visões existentes. O motor limita a prova ao menor prazo entre fim comercial inclusivo e início da próxima vigência. Código FIPE, proveniência MY e digests semânticos de valores/condições e Spec participam da revisão de fatos, mesmo quando o ID da linha não muda. Timestamps de observação não viram evidência nova. Nenhuma validação de integridade/publicação foi alterada.

- [Snapshot QA](receipts/planner-v2-m1-readonly-qa.json).
- [Matriz completa V1 × V2 e recibo de replay](receipts/planner-v2-m1-shadow-qa.json).
- [Verificação de preservação e observação operacional](receipts/planner-v2-m1-readonly-verification-qa.json).
- [Validações e baseline](receipts/planner-v2-m1-validation.json).

Política 701, SUPERVISED, cinco marcas habilitadas, Ford OFF, Watcher ON/autoRun=false/4x e Generation Classifier OFF foram preservados. O SELECT registra limites diários USD 0,10, mensais USD 10 e concorrência global 1; não interpreta esses valores como autorização de execução. Continuam 86 reservas e 16 UNKNOWN, com hash financeiro preservado nas leituras de controle.

A operação V1 não foi pausada. Entre a leitura inicial e a captura principal surgiu o job `413ecdc0-005a-42b8-b581-70084f011852`, SPEC_INTELLIGENCE/BAIC, provider runtime-spec-source, revisão 701, criado às 01:38:07 UTC e concluído às 01:38:16 UTC. A contagem global passou de 1150 para 1151. Isso foi observado na execução existente; não foi disparo M1, e não criou reserva. O recibo não declara que o ambiente inteiro permaneceu sem atividade.

## Universo auditado

| Escopo             | Entidades | Decisões/projeções |
| ------------------ | --------: | -----------------: |
| BRAND              |         5 |                  5 |
| MM                 |        16 |                 48 |
| MMV                |        49 |                196 |
| MMV_MY             |        17 |                 34 |
| PRODUCT            |        52 |                416 |
| SOURCE_OPPORTUNITY |         8 |                  8 |
| Total              |       147 |                707 |

Inclui o MM sem MMV, cinco MMVs sem produto ativo, 32 MMVs sem MY ativo e produtos ativos privados. VW foi normalizada para VOLKSWAGEN conforme a função imutável existente; nenhuma identidade foi criada/fundida para isso.

As 312 projeções de cobertura dos produtos são comparáveis à auditoria anterior. As 104 projeções adicionais de produtos tratam pesquisa Price/Spec separada da aplicação.

| Marca      | Produtos | Sem MM | Sem MMV | Sem FIPE | Sem MY canônico | Sem preço corrente | Spec completa não comprovada |
| ---------- | -------: | -----: | ------: | -------: | --------------: | -----------------: | ---------------------------: |
| BAIC       |        2 |      0 |       0 |        0 |               0 |                  0 |                            2 |
| GWM        |       10 |      1 |       2 |        9 |               9 |                  5 |                           10 |
| Jeep       |       22 |      6 |       6 |       19 |              19 |                  7 |                           22 |
| Kia        |        2 |      0 |       0 |        0 |               0 |                  0 |                            2 |
| Volkswagen |       16 |      0 |       0 |        6 |               7 |                  9 |                           16 |
| Total      |       52 |      7 |       8 |       34 |              35 |                 21 |                           52 |

FIPE: 34 lacunas totais = oito sem MMV + 26 com MMV sem confirmação. MY: 35 = oito sem MMV + 27 com vínculo MMV. Spec: 46 sem registro e seis com dados confirmados parcialmente, dos quais dois também têm itens pendentes de revisão. “52 sem completude comprovada” não apaga esses campos nem equivale a “52 sem Spec”. O denominador obrigatório continua indefinido.

Há um preço histórico expirado sem preço corrente, produto 616, classificado STALE. Os demais preços publicados e privados, inclusive Arcfox 1296/1297, foram apenas lidos.

## Matriz V1 × V2

| Classificação          | Linhas | Interpretação                                                                                  |
| ---------------------- | -----: | ---------------------------------------------------------------------------------------------- |
| AGREEMENT              |    155 | Ambas reconhecem fatos canônicos já satisfeitos                                                |
| CAPABILITY_LIMITATION  |    166 | Cobertura aberta com observação V1 equivalente; falta capability/contrato puro necessário      |
| OBSERVATION_LIMITATION |    386 | Sem observação equivalente, checkpoint sem outcome por objetivo ou comparação não certificável |
| V1_DEFECT              |      0 | Nenhum novo defeito é imputado à V1 somente por este snapshot                                  |
| V2_CONTRACT_ISSUE      |      0 | Nenhuma ambiguidade de correlação permaneceu na matriz real                                    |

| Marca      | Concordâncias | Limitações de capability | Limitações de observação |
| ---------- | ------------: | -----------------------: | -----------------------: |
| BAIC       |            10 |                        2 |                       29 |
| GWM        |            24 |                       41 |                       87 |
| Jeep       |            53 |                       81 |                      120 |
| Kia        |            10 |                        2 |                       20 |
| Volkswagen |            58 |                       40 |                      130 |

As 88 correlações de FIPE/MY com checkpoints MMV preservam a existência da avaliação V1, mas o checkpoint não prova outcome por objetivo. Não foi executado o Planner V1 novamente: seus RPCs podem materializar trabalho. As ausências de linhas comparáveis não são declaradas defeitos ou DEAD_CODE.

Em toda a matriz há 201 projeções SATISFIED, 420 WAITING_CAPABILITY e 86 WAITING_DEPENDENCY. São estados de contrato/projeção, não a fila operacional. Nenhuma decisão autoriza execução. Limitações de observação e de capability podem coexistir na mesma linha; todos os blockers permanecem no JSON, mesmo quando a classificação principal é apenas uma.

Os defeitos arquiteturais comprovados na Fase 1 permanecem documentados na arquitetura. Os testes sintéticos verificam também a classificação V1_DEFECT para completude Spec indevidamente resolvida e V2_CONTRACT_ISSUE para correlação ambígua; esses cenários não são apresentados como ocorrências reais desta captura.

## Capabilities e contratos ainda faltantes

| Lacuna                                                       | Consequência M1                                                 | Contrato necessário antes de execução V2                                                   |
| ------------------------------------------------------------ | --------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| Pesquisa Price/Spec por MM/MMV sem product_id/MY             | Logical eligibility pode ser verdadeira, mas WAITING_CAPABILITY | Handshake versionado do executor por escopo; resultado observacional sem inventar produto  |
| Fonte autorizada/aplicável por objetivo                      | sourceAvailable=null, não se promove snapshot HTTP em prova     | Adapter puro com origem, autoridade, segmento e verificador de domínio                     |
| Agenda efetiva, inclusive Watcher autoRun=false              | schedule=UNKNOWN, sem recalcular semântica por fora do Flight   | Leitura pura da agenda/eligibilidade atual, sem tick/checkpoint mutante                    |
| Revisão humana reconciliada                                  | Nenhum cache vira decisão acionável                             | Adapter do contrato vivo com revisão/fingerprint de fatos e revalidação transacional atual |
| Revisão semântica, purpose, retries, lease e outcome legados | UNMAPPED/UNKNOWN; sem inferir conclusão por COMPLETED           | Tradução verificável de escopo, recibos e limites atuais, sem reset por versão de política |
| Completude de catálogo/Spec                                  | UNKNOWN/PARTIAL, sem percentual inventado                       | Predicados e denominadores aprovados, campos NOT_APPLICABLE comprovados                    |
| Múltiplos produtos no mesmo MMV/MY                           | Roll-up CONFLICTING                                             | Reconciliação canônica autorizada; não fundir produtos automaticamente                     |
| Admissão financeira V2                                       | Sem “saldo disponível”, reserva ou send                         | Reutilizar preflight/reserva/Gate/conciliação existentes somente em fase autorizada        |
| Durabilidade/autoridade operacional                          | Obrigações somente em memória                                   | Ledger/outbox, fencing, adoção de jobs existentes e corte global em fase posterior         |

A M1 não propõe habilitar todos os adapters indiscriminadamente nem ampliar permits antigos. Esses bloqueios têm condição de recuperação observável e não exigem autorização manual por job para mascarar uma lacuna de contrato.

## Testes, reprodução e riscos

38 testes novos passaram: 24 no core e 14 no adapter. Cobrem determinismo, idempotência, independência da V1, revisões semânticas, seis escopos, cinco marcas, MM sem MMV, MMV sem MY/produto, múltiplos MYs, provas expiradas/contraditórias, próximo período de preço, Spec parcial, falha/backoff/limite, UNKNOWN, budget, revisão, ausência de produto fictício, dedupe e projeção órfã.

O typecheck e build globais passaram após isolar os exports. Lint e formatação dos arquivos M1 passaram. As verificações globais de lint/test/format foram executadas e permanecem com falhas da baseline, detalhadas no recibo: sete erros de lint e nove testes falhando reproduzidos numa cópia do core em HEAD 56fa2036, além de 401 arquivos com formatação anterior fora desta alteração. Não foram corrigidos agentes ou testes legados para expandir este escopo.

Ambiente local: Node 24.18.0, enquanto o repositório declara Node 22.x; essa divergência é risco residual para CI. Os subprocessos Vitest/tsx foram inicialmente bloqueados pelo sandbox com EPERM; as verificações posteriores foram executadas com escalonamento local autorizado, sem ampliar o acesso operacional ao QA.

Reprodução a partir da raiz, sem conexão ao banco:

```powershell
pnpm --filter @compra-car/core exec vitest run test/planner-v2.test.ts
pnpm --filter @compra-car/adapter-supabase exec vitest run test/planner-v2-shadow.test.ts
pnpm --filter @compra-car/agents exec tsx planner-v2-shadow-cli.ts --input ../../docs/agents/receipts/planner-v2-m1-readonly-qa.json --output ../../tmp/planner-v2-m1-replay.json
```

O CLI é opt-in e offline. Não possui modo de execução, aprovação, publicação ou despacho. Para nova captura, usar o SELECT constante do reader por transporte QA autorizado, sem executar funções operacionais de planejamento.

Rollback local: retirar os módulos M1, seus exports dedicados e artefatos documentais. Não há migração, estado de banco ou serviço implantado a reverter. Não reverter nem reexecutar decisões, jobs ou recibos financeiros existentes. Production e Legacy permaneceram fora do escopo.

**Parecer:** M1 implementada como core e shadow somente leitura, com limites de comparação explicitados. Não constitui aceite da convergência operacional V2 e não autoriza M2 ou deploy. As falhas globais da baseline e as capabilities listadas permanecem pendentes.
