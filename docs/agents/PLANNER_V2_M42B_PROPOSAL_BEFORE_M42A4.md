# Planner V2 — proposta de execução M4.2B

M4.2A.4: **NO-GO mantido**. [Matriz operacional e limites](PLANNER_V2_M42A4_QA.md). Há provas positivas isoladas de Web, Scheduler, Consumer, Watcher integrado, Worker concorrente, crash e settlement durante drenagem. Ainda faltam execução dos nove contratos com extratores/adapters reais nos candidatos finais e rollback funcional completo dos cinco serviços. Os 3.966 testes e quarenta casos SQL não substituem essas provas. O pacote é de revisão, não autorização nem pacote certificado de corte. QA continua V1/epoch 1/revisão 1; nenhuma autoridade foi alterada.

Atualização M4.2A.3: **NO-GO mantido; pacote ainda não executável para aprovação.** O candidato liga o ciclo ao Worker e versiona o leitor/reconciliador, mas a demonstração dos cinco binários, Watcher pré-candidato, intenções manuais duráveis, projeção de negativas de admissão e rollback com CAS real continuam pendentes. CI funcional passa, dívida de formatação permanece explícita. [Matriz e recibos atuais](PLANNER_V2_M42A3_QA.md). As condições históricas abaixo descrevem a baseline M4.2A.2; não representam ausência das correções candidatas nem certificação delas. Nenhum DRAINING/cutover autorizado ou executado.

**NÃO AUTORIZADA. NÃO EXECUTADA. Estado atual: NO-GO.** Esta proposta complementa o [plano M4.2](PLANNER_V2_M42_CUTOVER_PLAN.md) com os achados da [certificação M4.2A.2](PLANNER_V2_M42A2_QA.md). Não é migration nem comando para mudar a autoridade.

## Condições de entrada obrigatórias

1. **Um controlador operacional do ledger no Worker existente.** Provar automaticamente FactChange → reconciliação → obrigação READY → admissão → job → claim → outcome → nova reconciliação. O loop atual só reivindica jobs V2 previamente materializados e a atualização shadow só roda em V1. Não inserir outro Planner, fila ou Worker para preencher essa lacuna.
2. **Contrato ativo de leitura/reconciliação.** Remover a dependência lógica de authority=V1 do leitor e do frame somente mediante contrato versionado, testado com epoch e replay concorrente. A preparação pode continuar inativa; a guarda de operação QA permanece fechada até aprovação específica.
3. **Cinco serviços e papéis com caminhos positivos homologados.** Web deve continuar permitindo fatos/decisões autorizados sem abrir execução; Scheduler/Consumer devem manter intake e agenda compatíveis com o ledger; AI legado fica pausado; análise integrada mantém preflight/limites. Demonstrar recuperação após alterações manuais e após uma janela natural. Auditar a elegibilidade dos produtores reais, inclusive a exigência de probe FIPE no extrator atual de opções de MY, sem presumir independência por ter injetado opções na fixture de execução. O fato de produtores antigos serem corretamente recusados não certifica essa disponibilidade.
4. **Rollback com binários compatíveis com epoch configurado.** A imagem antiga que usa V1/1 fixo não serve como rollback após incremento do epoch. Preparar versões com pin explícito; proibir descoberta/adoção automática do epoch.
5. **CI e revisão Web.** Resolver as 52 falhas Web reveladas ou registrar uma decisão fundamentada para cada risco fora do corte, incluindo revisões e autorização. Corrigir/aceitar explicitamente o passivo de warnings/formatação sem afrouxar regras ou remover testes. Reexecutar lint, typecheck, testes, formatação, build, os 34 casos e as 18 regressões sobre os SHAs candidatos.
6. **Passivos com disposição congelada.** Preservar as 16 UNKNOWN e seu saldo, os sete handoffs desabilitados e as revisões sem associação. Cada item deve ter dono, motivo, recuperação e proteção contra replay. Não usar o corte para reconciliar custo sem recibo, ativar handoff ou inventar associação.

Enquanto qualquer condição estiver aberta, a decisão é NO-GO. Não agendar uma troca de autoridade apenas porque o kernel de execução passou nos testes isolados.

## Artefato a aprovar antes da execução

Um pacote único deve identificar: SHAs dos cinco serviços e da imagem de rollback; hashes/ACLs dos roots; migration futura de autoridade/CAS; protocolo/epoch esperado em cada serviço; fronteira dos eventos; recibos de CI; matriz de obrigações; janela de observação e critérios de aborto. A migration deve manter catálogo, financeiro e revisão sob seus validadores atuais.

A futura autoridade deve mudar somente por CAS que compare autoridade, epoch e revision e registre a transição atomicamente. Apenas o controlador administrativo restrito pode fazer essa transição; roles de Web/Worker/cron não recebem permissão genérica para abri-la. Cada transição, inclusive rollback, incrementa epoch e revision. Mudança de configuração de serviço não equivale a mudança de autoridade.

## Sequência proposta após aprovação explícita

| Etapa | Ação | Evidência para avançar |
| --- | --- | --- |
| 0 — congelar baseline | Registrar política 701, catálogo, preços/decisões, outbox, jobs/leases, autorizações, sends e financeiro; comparar mudanças paralelas e versões | Contagens/hashes atuais e zero drift; pacote candidato fechado |
| 1 — preparação de controle | Aplicar somente a migration revisada de estados/guards/CAS; instalar binários preparados sem iniciar despacho V2 | Guardas negam execução V2 antes do epoch correto; papéis/grants e rollback revisados |
| 2 — DRAINING | CAS V1/1/rev1 → DRAINING/2/rev2; suspender novas admissões V1 por autoridade, mantendo policy 701 | Produtor antigo recusado; nenhum job/reserva novo; settlement anterior continua funcionando |
| 3 — drenar/expor passivos | Aguardar claims/leases/autorizações vivos; reconciliar checkpoints conhecidos; manter respostas perdidas UNKNOWN | Todo trabalho vivo tem disposição comprovada; nenhuma autorização ALLOWED é tomada como "não enviada" |
| 4 — reconciliar fronteira | Consumir fatos capturados durante drain; verificar cobertura/obrigações/revisões e recuperação | Nenhuma obrigação órfã; frontierPending=0 no frame de corte; eventos seguintes continuam duráveis |
| 5 — V2 | CAS DRAINING/2/rev2 → V2/3/rev3; iniciar um único controlador e Workers configurados V2/3 | Materialização exclusivamente pelo ledger; claim sem planejamento V1; Gate/reserva e concorrência intactos |
| 6 — observar | Acompanhar uma janela natural completa e a próxima fronteira de dia/orçamento | Veículos que avançaram, cobertura comprovada, revisões acionáveis, bloqueios/retries, custo e reservas; não apenas contagem de jobs |
| 7 — aceite | Comparar os critérios com baseline e recibos; manter registro por marca/agente/fronteira | Nenhuma falha financeira/integridade, nenhum replay indevido e nenhuma perda de progressão |

Os números de epoch acima partem do estado atual V1/1/rev1. Se o baseline mudar, recalcular os próximos valores a partir do CAS; nunca reutilizar um valor antigo. Não editar a política 701 para facilitar a janela de teste. Não criar chamada paga de demonstração nem aprovar automaticamente um MSRP encontrado.

Price/FIPE/MY/Spec continuam independentes quando elegíveis; fontes insuficientes geram recuperação observável, sem produtos fictícios. Resultados de investigação não viram aplicação ou cobertura automaticamente. O Watcher deve preservar Watcher ON/autoRun OFF/4x e Generation Classifier OFF, respeitando o significado verificado dessa configuração.

## Aborto e rollback

Abortar por: violação do Gate/orçamento/concorrência; nova execução V1 após o corte; duplicação de work/send/publicação; perda de evento; identidade/MY aplicado sem prova; falso SATISFIED; revisão impossível de concluir; falta de progressão sem recuperação; erro recorrente de claim/57014; serviço sem papel/epoch homologado.

Rollback proposto: CAS V2/3 → DRAINING/4; drenar/conciliar autorizações já concedidas; preservar UNKNOWN; CAS DRAINING/4 → V1/5; iniciar **binários homologados para V1/5**. Consumir eventos remanescentes sem replay pago. Confirmar que produtores V1/1 e V2/3 continuam recusados e que nenhuma segunda autoridade permaneceu ativa.

Não restaurar catálogo/finanças por snapshot, reduzir epoch, apagar auditoria, liberar reserva desconhecida ou repetir um send como teste. Settlement de execução anterior deve continuar disponível com autorização/recibo exatos, sem conceder nova investigação. A reversão de código precisa manter esse contrato.

## Limite do ensaio já executado

M4.2A.2 ensaiou os mecanismos de admissão/claim, financeiro e recuperação, mais DRAINING/rollback em PostgreSQL sem rede com dados e uso explícitos de fixture. O QA permaneceu V1/1. O ensaio não substitui a implementação/certificação do controlador autônomo e dos caminhos positivos dos cinco serviços. Essas são as condições C1–C4 abertas no relatório; o CI Web é C5.

**Próxima decisão objetiva:** revisar e fechar C1–C5 em preparação ainda sem corte. Somente depois apresentar um pacote M4.2B executável para nova aprovação. Este documento não autoriza DRAINING nem solicita aprovação com os bloqueios atuais.
