# Planner V2 ? M4.2A.4: certifica??o operacional final

**C1?C5 fechados no escopo de prepara??o. GO para decis?o sobre o pacote M4.2B; execu??o do corte n?o autorizada.** A certifica??o operacional ocorreu exclusivamente em ambientes Docker descart?veis. QA real recebeu apenas leituras: continua V1/epoch 1/revision 1, pol?tica 701 e guarda operacional fechada. Nenhuma imagem ou migration candidata foi publicada/aplicada. Production e Legacy permanecem intactos.

Refer?ncias: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [M4.2A.3](PLANNER_V2_M42A3_QA.md), [proposta execut?vel M4.2B](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md). O [relat?rio intermedi?rio](PLANNER_V2_M42A4_INTERMEDIATE.md) preserva os NO-GO anteriores; a conclus?o atual depende dos recibos finais abaixo.

## Matriz C1?C5

| Crit?rio | Antes | Resultado e prova verific?vel |
| --- | --- | --- |
| C1 ? controlador | Ciclo incompleto, negativa de budget apenas retornada, outcomes confundidos com COMPLETED | **PASS em isolamento.** Mesmo Worker e adapters reais: oito contratos de jobs e contrato humano, 48 jobs/48 outcomes verificados nas cinco marcas. FactChange ? frame ? READY ? admiss?o ? claim ? outcome ? reconcilia??o. Revis?o MY entrou em WAITING_HUMAN, recebeu REJECT pelo reposit?rio usado pelo Web e manteve a decis?o. [Native runtime](receipts/planner-v2-m42a4-native-runtime.json), [matriz por contrato](receipts/planner-v2-m42a4-contract-matrix.json). |
| C2 ? reconcilia??o | Leitura condicionada a V1, retomada e proje??o de evid?ncia incompletas | **PASS em isolamento e leitura de QA.** Dois processos interrompidos durante STAGING, retomada ap?s expira??o controlada do lease, replay e converg?ncia. Frame nativo final: 92 linhas, zero READY operacional e zero eventos pendentes. Nove proje??es hist?ricas do fixture permanecem fora do frame ativo, sem apagar estados. [Frame atual](receipts/planner-v2-m42a4-current-frame-runtime.json), [crash/retomada](receipts/planner-v2-m42a4-runtime.json). |
| C3 ? servi?os/fatos | Web administrativo perdia fencing; inten??es manuais e Watcher ainda dependiam de caminhos V1 | **PASS em isolamento.** Next + GoTrue + TLS interno, roles reais: MM criado e replay deduplicado. Scheduler/Consumer reais criaram janela, artigo e revis?o; Watcher integrado executou no mesmo Worker, com preflight/Gate/reserva/send/checkpoint/settlement. AI legado ficou PAUSED e tentativa ON foi recusada. FIPE/MY independentes no produtor SQL real, n?o somente em op??es injetadas. [Web](receipts/planner-v2-m42a4-web-runtime.json), [intake](receipts/planner-v2-m42a4-intake-runtime.json), [Watcher](receipts/planner-v2-m42a4-watcher-runtime.json), [20 op??es MY](receipts/planner-v2-m42a4-my-options.json), [fatos manuais](receipts/planner-v2-m42a4-manual.json). |
| C4 ? release/rollback | Aus?ncia de cinco imagens e de CAS administrativo exercitado com os bin?rios | **PASS em isolamento.** Imagens imut?veis do mesmo Git SHA; CAS V1/1 ? DRAINING/2 ? V2/3 ? DRAINING/4 ? V1/5. Settlement anterior concluiu durante DRAINING. Worker V1/1 e produtor V2/3 obsoletos recusados. V1/5 registrou, admitiu, reivindicou e concluiu trabalho zero-provider pelo Planner V1 real, com as 13 migrations M44 instaladas. Web/Scheduler/Consumer/AI legado tamb?m retornaram com pin V1/5. [Imagens](receipts/planner-v2-m42a4-images.json), [cinco servi?os](receipts/planner-v2-m42a4-services-rollback.json), [asset administrativo](receipts/planner-v2-m42a4-release-asset.json). |
| C5 ? CI | Falhas hist?ricas e formata??o sem aceite delimitado | **PASS funcional; d?vida de formata??o explicitamente aceita neste escopo.** `pnpm lint`, `pnpm typecheck`, `pnpm test -- --maxWorkers=2` e `pnpm build`: PASS. 3.981 testes passaram, 19 skips hist?ricos preservados. `pnpm format:check`: FAIL por exatamente os mesmos 362 arquivos hist?ricos, sem arquivos novos nem altera??o de seus hashes. Regra/ignores preservados. [CI](receipts/planner-v2-m42a4-ci.json), [auditoria da d?vida](receipts/planner-v2-m42a4-format-audit.json). |

O frame operacional corrente ? a autoridade da proje??o. Estados de snapshots hist?ricos n?o podem ser contados como READY atual. O harness passou a usar o mesmo filtro de frame da sele??o SQL; o recibo separado conserva a prova anterior sem reescrever hist?ria.

## Causas raiz e corre??es compartilhadas

| Causa | Corre??o / recupera??o |
| --- | --- |
| IDLE interrompia admiss?o apesar de frame SQL atual | Reutiliza??o do frame conclu?do; f?brica continua revalidando epoch, fronteira, fatos, evid?ncia, pol?tica e finan?as. |
| Recusa de budget/prepara??o n?o era obriga??o observ?vel | Negativa dur?vel, idempotente e versionada, com WAITING_BUDGET/recupera??o por capacidade ou mudan?a v?lida; somente recusas de prepara??o enumeradas s?o interceptadas. Autoriza??o, integridade e infraestrutura propagam. |
| Cancelamento de admiss?o consumia tentativa; sele??o e f?brica divergiam | Predicado compartilhado de retry. Cancelamento sem execu??o n?o consome tentativa. Lease v?lido e qualquer send/reserva UNKNOWN impedem replay financeiro. |
| Lease fechava antes de callback completar summary nativo | Outcome l? run atual e comprova correla??o de escopo, tipo, tempo, evid?ncia e recibos financeiros. COMPLETED nunca satisfaz cobertura por si s?. |
| Alias PRODUCT pertencia ao MMV, mas contrato nativo exigia outro escopo | Ponte ?nica de produto existente + MMV/MY can?nicos, sem produto de substitui??o. Price/Spec pagos s? s?o anunciados com pedido limitado e prova atual. |
| Guard futuro bloqueava RPC STABLE por FOR SHARE em transa??o read-only | Validador preparado distingue leitura de escrita e verifica o mesmo token expl?cito. A guarda QA permanece incondicionalmente fechada. Escritas financeiras mant?m locks, preflight e timeout de 8s. |
| FIPE usava UNMAPPED e igualdade literal de marca | Contexto de investiga??o FIPE versionado, sem classific?-lo como prova oficial. Igualdade usa o normalizador can?nico existente; outros predicados/ACLs preservados. Parallelum continua secund?ria. |
| Cart?o conhecido consumido como nova identidade em escopo errado | Um predicado compartilhado na inspe??o e admiss?o compara MM/MMV e cat?logo ativo/inativo. N?o cria identidade a partir de texto gen?rico. |
| Revis?o execut?vel n?o aparecia porque ?ndice factual era atualizado somente pelo tick V1 | Extra??o da mesma atualiza??o factual limitada a quatro alvos, ligada ? reconcilia??o shadow. Wrapper V1 continua cercado; rotina compartilhada n?o produz jobs. Adapter usa `isActionableReview`, inclusive revis?o MY/FIPE antes de aplica??o/produto. |
| Cliente administrativo e Watcher usavam fronteiras incompat?veis | Cliente comum com epoch expl?cito; fatos/inten??es dur?veis independentes da autoridade de jobs. Watcher usa a f?brica e financeiro existentes; execu??o AI legada proibida. |

As 13 migrations M44 e quatro pr?-requisitos M43 est?o listadas, ordenadas e com SHA-256 no [manifesto de migrations](../../ops/planner-v2/m42a4-migrations.json). Nenhuma altera a pol?tica 701, publica pre?o incerto, libera UNKNOWN, cria outro Planner/Worker ou ativa handoffs.

## Evid?ncia operacional e limites financeiros

O ensaio nativo usou os produtores/extratores SQL e adapters TypeScript reais, PostgREST, roles observadas e dois processos do Worker existente. MM/MMV sem produto foram pesquisados sem inventar produtos para viabilizar executores. Os quatro produtos can?nicos congelados do ensaio s?o 1354, 1233, 1234 e 1220. Dados estruturais de teste e snapshots/HTML de transporte s?o fixtures declaradas, n?o um clone do QA nem afirma??es de pre?os atuais.

| Marca | Jobs com outcome verificado |
| --- | ---: |
| BAIC | 6 |
| GWM | 16 |
| Jeep | 7 |
| Kia | 12 |
| Volkswagen | 7 |

Os nove sends de investiga??o nativa t?m hashes distintos, uma reserva/settlement por send e uso medido **simulado** de US$ 0,000648 no total. O Watcher integrado possui prova adicional de um send e US$ 0,000072 simulados. N?o s?o faturas externas; houve zero chamada a provedor externo e zero gasto/reserva/send V2 em QA. Gate, limites di?rios/mensais, budget por agente, concorr?ncia 1, atribui??o, checkpoint e UNKNOWN foram exercitados nos contratos financeiros reais. Os 40 casos transacionais incluem budget negado, UNKNOWN, crash/checkpoint, dedupe e settlement em DRAINING.

Outcomes negativos e parciais continuam lacunas: SOURCE_UNAVAILABLE, INSUFFICIENT_EVIDENCE e PARTIAL s?o rastre?veis e n?o publicam pre?o/Spec/MY. A rejei??o MY n?o criou novo finding nem aplicou MY. A ponte can?nica Spec foi executada como zero-provider; a promo??o Price usou o contrato nativo Price ap?s valida??o, sem uma segunda investiga??o paga da ponte.

## QA real preservado

[Auditoria final 22:50 UTC](receipts/planner-v2-m42a4-qa-2250-readonly.json): V1/1/rev1, pol?tica 701, 599 obriga??es shadow, 96 roots sem drift, zero diverg?ncia de proje??o e zero eventos pendentes ap?s ciclo natural. Zero bindings/leases/dispatch receipts V2; 88 reservas e 16 UNKNOWN preservados. Os hashes permanecem iguais aos da leitura inicial: pol?tica `f26160bda3d7b48fdaa3f23a174b2f32`, finan?as `80bcc5be3ffeba4e50b9148f931a94e7`, produtos `a11c3ff9c1fa3e7d352eced512c03123`.

Os sete handoffs continuam desabilitados. Watcher ON/autoRun OFF/4x, Generation Classifier OFF, cinco marcas ON e Ford OFF permanecem escolhidos pelo operador. A [leitura de servi?os](receipts/planner-v2-m42a4-qa-services-readonly.json) comprova os SHAs implantados anteriores e zero vers?es candidatas aplicadas. A sa?de observada de QA n?o ? apresentada como execu??o V2.

## Imagens, pacote e rollback

Cinco imagens locais: Git SHA `4bf9c21c42080ddec88eabc926fcd93369ed74db`, Node 22.24.0 e `BOOTSY_PLANNER_REQUIRE_EXPLICIT=true`. O [invent?rio](receipts/planner-v2-m42a4-images.json) fornece digests completos e hash do contexto Git imut?vel. N?o cont?m Legacy, segredos ou `.local-reports`. Mesmos bin?rios foram exercitados com V2/3 e rollback V1/5; n?o existe ado??o autom?tica do epoch consultado.

O [asset administrativo preparado](../../ops/planner-v2/M42B_APPROVAL_REQUIRED_guard.sql) exige aprova??o identificada, role administrativa, DRAINING/epoch/revision expl?citos e hash exato da guarda. OPEN/CLOSE, drift, role e epoch foram certificados apenas em banco descart?vel. N?o faz CAS, jobs, reserva ou send. Seu uso em QA pertence ? futura aprova??o M4.2B.

[package-release.mjs](../../ops/planner-v2/package-release.mjs) gera `source.tgz`, `fixtures.tgz`, `evidence.tgz`, manifests por arquivo e hashes dos tr?s arquivos, al?m de `source.patch` incremental e `integration.patch` consolidado. Os tr?s arquivos devem ser extra?dos na mesma raiz para preservar refer?ncias e testes. Snapshots e recibos hist?ricos n?o s?o apagados. O pacote ? local; n?o houve push, deploy, publica??o ou corte.

O rollback operacional ? CAS ? DRAINING em epoch novo ? settlement comprovado ? fechar guarda aprovada ? CAS ? V1 em outro epoch novo, com pins expl?citos nos cinco servi?os. Preservar schema/ledger/outbox/decis?es e financeiro; nunca restaurar cat?logo por dump, reduzir epoch, apagar hist?rico ou converter UNKNOWN em zero.

## Riscos e decis?o restante

O aceite certifica prepara??o e execu??o isolada, n?o substitui a observa??o de uma janela natural V2 ap?s futura aprova??o. Antes de qualquer corte, repetir baseline/hash/grants, conferir altera??es paralelas, pap?is e pins, fronteira atual e disposi??es dos 16 UNKNOWN, sete handoffs e revis?es sem associa??o. Os passivos continuam bloqueados/protegidos com recupera??o; n?o foram inventadas associa??es nem recibos.

A pagina??o do leitor acima do limite expl?cito de 2.000 bindings continua uma limita??o de capacidade j? registrada na M43: falha fechada, nunca truncamento silencioso. N?o foi atingida por este universo; suspender uma futura expans?o antes desse limite, mantendo a condi??o observ?vel. Qualquer drift ou mudan?a no baseline invalida os valores de CAS/pins preparados e exige novo pacote revisado, sem descoberta autom?tica.

**Pr?xima decis?o:** aprovar ou rejeitar a execu??o M4.2B com o pacote e a sequ?ncia vinculados. Nenhuma autoriza??o de corte est? impl?cita neste PASS de prepara??o.
