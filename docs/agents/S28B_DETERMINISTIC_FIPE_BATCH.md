# Fila FIPE determinística de escopo aprovado

O lote estende a autorização FIPE já versionada em `profiles.fipePilot`. Uma referência única vincula até 11 pares MMV/evidência das marcas Ford e Jeep. A autorização exige Admin/Master, revisão vigente, justificativa, pausa prévia, fila vazia, FIPE habilitado, admissão paga fechada e um slot global e por marca. A revisão do lote usa DISABLED com pausa desligada. O Global AI Gate permanece OFF. SHADOW continua somente planejamento.

O próprio `claim_next_agent_job` avança o lote. Sob o lock de admissão existente, reavalia os pares autorizados e materializa no máximo um FIPE pelo materializador 28B. Claim, materializador e preflight do Worker conferem escopo, evidência vigente, revisão obrigatória, switch e pausa. O Worker existente consome Agent Jobs e registra a execução. O staging de findings fica restrito ao MMV do job em execução. O perfil e os switches dos demais agentes são preservados.

O identificador do lote e a chave determinística do MMV/evidência ligam os jobs e seus recibos. O ciclo conserva jobs em execução durante pausa, impede novos claims e reavalia os itens restantes depois da conclusão. Um job falho é terminal para esta autorização. Uma reinicialização reconhece os jobs criados e não repete execução cujo estado esteja incerto. Um RUNNING sem conclusão por falha de infraestrutura requer conciliação operacional antes de continuar. Ao terminar o escopo, a rotina grava resultados na revisão auditada e restaura a pausa. Não materializa MY ou Price.

O pacote modifica apenas o contrato do banco. A Web e o Worker já implantados usam os mesmos RPCs e a mesma fila. Antes da autorização, validar a migration com os testes transacionais locais, conferir identidade de QA, revisão, snapshots, switch, gate, slots e o conjunto de 11 recibos originalmente observados em SHADOW. Confirmar a identidade Admin por operação normal no Flight Control, mantendo a pausa. Registrar uma única autorização com o ator dessa revisão.

Em incidente, fechar a pausa pelo Flight Control e preservar os recibos do lote. Após verificar o trabalho em andamento, a retomada pode usar a mesma autorização imutável. A análise de custos, a aprovação dos candidatos e as etapas pagas continuam sujeitas aos contratos anteriores.

## Resultado do primeiro lote em QA

A migration `20261211195000_qa_s28b_deterministic_fipe_batch.sql` (SHA-256 `AE143D50484E63F59FC269882F40EEC2EE50F8B7E61134504B51781CF4E2E9D7`) foi aplicada com guardas transacionais e registrada como `20261211200351`. O Worker `8a02e27b-c135-419d-9d0d-1985129de14e` e a Web `e60d0ac2-f824-4164-a94d-80d007bf7898` permaneceram ativos.

A revisão 27 preparou DISABLED pausado. A revisão 28 autorizou os 11 recibos pela referência `1df88051-9102-40bb-810e-c4923e4c0925`. A revisão 29 encerrou o lote e restaurou a pausa após 96,3 segundos. A Orquestração do Flight Control mostrou 11 jobs, nove concluídos e dois com falha. O Catálogo confirmou duas revisões pendentes no Ranger XL CD AT.

| MMV | Resultado | Observações de candidato | Findings novos |
| --- | --- | ---: | ---: |
| Ford Ranger XL 2.0 CD Diesel 4x4 AT | Concluído, aguarda revisão | 6 | 2 |
| Ford Ranger Raptor 3.0 V6 Bi-turbo 4WD AT 2026 | Concluído sem correspondência confiável | 0 | 0 |
| Ford Ranger XL 2.0 CH Diesel 4x4 MT | Concluído sem correspondência confiável | 0 | 0 |
| Ford Ranger XL 2.0 CH Diesel 4x4 AT | Concluído sem correspondência confiável | 0 | 0 |
| Ford Ranger XL 2.0 CS Diesel 4x4 MT | Concluído, aguarda revisão | 4 | 2 |
| Ford Ranger XL 2.0 CS Diesel 4x4 AT | Concluído, aguarda revisão | 4 | 2 |
| Ford Ranger XL 2.0 CD Diesel 4x4 MT | Concluído, aguarda revisão | 6 | 2 |
| Ford Ranger XLS 2.0 4x4 | Concluído, aguarda revisão | 4 | 1 |
| Jeep Compass BLACKHAWK HURRICANE FLEX 2027 | Falha FIPE_HTTP_502 | — | 0 |
| Jeep Compass LONGITUDE NIGHT EAGLE MHEV 2027 | Falha AGENT_JOB_EXECUTION_FAILED, causa específica indisponível | — | 0 |
| Jeep Compass SERIE S MHEV 2027 | Concluído sem correspondência confiável | 0 | 0 |

Os nove recibos de conclusão registraram 203 requisições FIPE, 120 observações de avaliação e 24 observações de códigos candidatos, deduplicadas para nove registros novos e nove findings em cinco MMVs. Os quatro resultados sem correspondência expuseram apenas a dependência de autorização para eventual MY pago. Os dois jobs falhos não liberaram próxima etapa. Não houve fallback, novas reservas, permissões Price, consumo OpenAI ou aprovação canônica.

O lote fechou com zero jobs ativos, os oito switches preservados e os limites de US$ 10/mês, US$ 1/dia, US$ 0,50/dia por agente e um slot global e por marca. Marco zero, ledger, catálogo canônico e as 12 reservas UNKNOWN de US$ 18,440742 permaneceram iguais. A regressão PostgreSQL cobriu claim concorrente, limites, replanejamento, pausa, switch desligado, scoped staging, falha, fechamento e zero gasto.

O Blackhawk concluiu posteriormente por recuperação do mesmo ID de job. O contrato e o postflight estão em [Recuperação FIPE e prontidão multiagente](S28B_TRANSIENT_RECOVERY_AND_PAID_READINESS.md).
