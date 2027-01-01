# Planner V2 — M4.2A.3: integração e parecer de corte

**NO-GO. Implementação parcial. O pacote M4.2B ainda não está pronto para aprovação.**

QA permanece V1/epoch 1/revision 1, guarda operacional fechada. Nenhuma migration deste marco foi aplicada em QA e nenhum serviço foi publicado. Não houve DRAINING, dispatch, reserva ou send V2. Production e Legacy foram preservados.

Referências: [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md), [M4.2A.2](PLANNER_V2_M42A2_QA.md), [proposta M4.2B](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md).

## Matriz C1–C5

| Critério | Parecer | Evidência | Condição de saída restante |
| --- | --- | --- | --- |
| C1 controlador | NO-GO | Ciclo no Worker existente; reconciliação antes de admissão; V1 não consulta READY nem materializa. Claim V2 separado do planejamento V1. Recuperação READY → DISPATCHED e claim após crash testada. | Demonstrar ciclo inteiro com o binário candidato, os nove executores e adapters completos. Projetar duravelmente negativas de admissão/budget: retorno do preflight e log não substituem bloqueio reconciliado. |
| C2 reconciliação | PASS de componentes; NO-GO global | Leitura M43 V1/V2 com epoch/revision explícitos; replay, lease, retomada e isolamento de epoch. Attempts não provam cobertura. | Ensaio de metadados usa snapshot estrutural declarado. Falta comprovar snapshot completo, outcome e nova decisão nos binários. Limite de 2.000 bindings falha explicitamente; requer paginação antes de ultrapassar esse universo. |
| C3 serviços | NO-GO | Fatos separados de jobs; funções e ACLs observadas; 25 cadastros MM nas cinco marcas, replay e outbox. V1/1, DRAINING/2, V2/3, DRAINING/4 e V1/5 ensaiados. FIPE/MY independentes no produtor SQL e preflight TypeScript. | Análise Watcher pré-candidato sem produtor/builder V2 comprovado entre os nove contratos. Intenções manuais que retornam jobId precisam de persistência/recibo compatíveis com V2. Scheduler/Consumer e análise integrada completos não homologados positivamente. |
| C4 rollback | NO-GO | Pins explícitos, modo estrito; nenhum serviço adota epoch consultando o banco. Kernel SQL recusa epoch antigo e preserva settlement/UNKNOWN. | Faltam cinco imagens/binários certificados e ensaio do CAS administrativo real. UPDATE de autoridade em fixture não certifica gestão de release. |
| C5 CI | PASS funcional; NO-GO para CI integral verde | 3.951 testes passam, 19 skips históricos. Web 941/16 skips. Lint/typecheck nove pacotes PASS; build PASS. Nenhum teste removido ou novo skip. | format:check falha por dívida histórica. Arquivos alterados com aviso foram formatados, sem expandir ignores. Não declarar esse check PASS. |

Nenhum PASS de componente autoriza corte. C1, C3 e C4 são impeditivos independentes de CI.

## Integração e causas raiz corrigidas

O candidato em worktree isolado, branch fix/qa-planner-v2-m42a3-integration, integra Worker bf2d805e0ce8b60c0d0c78a2628ac309c0172506 e Web 07ac5427f750c586ac86377d63cf149419652ff6. O checkout anterior não continha todos os contratos do Web real. Suítes conflitantes foram preservadas também em arquivos web-baseline.test.ts. O [recibo de união](receipts/planner-v2-m42a3-service-source-merge.json) registra a resolução inicial, não certifica imagens.

A união inclui o histórico local M1–M4.2A.2 e seus recibos, antes ausentes da linha implantada. Aproximadamente dois milhões de linhas adicionadas são predominantemente snapshots e frames históricos, não código novo deste marco. O candidato exige revisão do diff consolidado antes de qualquer publicação. O worktree original foi preservado. Verificação de padrões nos 702 arquivos preparados não encontrou chaves privadas, chaves OpenAI, JWTs ou URLs PostgreSQL com senha; isso não substitui revisão de segurança.

Correções candidatas:

- Worker usa o ledger existente para reconciliar, consultar READY e admitir no máximo um alvo. V1 nunca chega à materialização V2; DRAINING não faz claim/send. Reassess Price e dispatch FIPE/MY legados após outcome ficam restritos a V1.
- O claim aceita a projeção DISPATCHED reconciliada somente com escopo, fatos, evidência, capability, política e epoch imutáveis. Não reaproveita permissão financeira antiga.
- Cancelamento de admissão exige auditoria na mesma transação e ausência de claim, lease, autorização, reserva e send. Ordinal de admissão difere de tentativa executada; quatro cancelamentos não consomem as três execuções permitidas. UNKNOWN/pago nunca recebem essa dispensa.
- QA concede INSERT/SELECT em watcher_source_state, mas claim invoker precisa de UPDATE. A migration concede apenas UPDATE nas colunas necessárias. Não transforma o executor em SECURITY DEFINER como atalho.
- Produtor real MY e preflight TypeScript deixam de exigir FIPE, mantendo identidade canônica, prova textual e dedupe. Cabeçalho com dois MYs é recusado, sem truncar o segundo.
- Fronteiras factuais usam autoridade/epoch explícitos e conservam autenticação/validadores. Oito nomes inexistentes foram retirados da lista RPC. Hash guards protegem os corpos alterados, inclusive finish/release e extrator.
- AI legado continua fisicamente pausado; não foi usado para contornar a lacuna Watcher pré-candidato.

No Web, defeitos reais incluíam Link sem destino, combobox sem contrato acessível, Spec desconhecida confundida com falso, datas, cobertura truncada e score comercial dependente de MSRP. Expectativas antigas foram confrontadas com autorização por feature, vigência e componentes atuais. Layout/fluxos existentes e validações de aplicação foram preservados. O PNG foi restaurado byte a byte da origem Web. [Auditoria de expectativas](receipts/planner-v2-m42a3-web-expectation-audit.json).

CI herdado não pode mascarar o resultado: removidos continue-on-error do typecheck/core, regressão compartilhada Generation e job integral legacy-regression. O smoke externo de PDF, explicitamente diagnóstico, mantém sua tolerância histórica e não substitui as suítes bloqueantes. Nenhum workflow foi disparado; Generation Classifier operacional continua OFF. A dívida de formatação foi conferida byte a byte contra as duas origens: 362 arquivos históricos e zero novos offenders no checkpoint final.

## CI e ensaios isolados

| Check | Resultado |
| --- | --- |
| pnpm exec turbo run test --force -- --maxWorkers=2 | 6/6 tasks PASS; core 1.780, pricing 71, OpenAI 224, Supabase 352/3 skips, agents 583, Web 941/16 skips |
| pnpm lint | 9/9 tasks PASS |
| pnpm typecheck | 9/9 tasks PASS |
| pnpm build | PASS Web/Next |
| pnpm format:check | FAIL por dívida histórica; [classificação](receipts/planner-v2-m42a3-format-audit.json) |
| Nove contratos financeiros | 34 PASS; tokens simulados, zero chamadas a provedor |
| Regressões execução | 20 PASS; concorrência, crash, revisão, cancelamento, budget, UNKNOWN |
| Transporte/reconciliação de metadados | 9 PASS; snapshot estrutural declarado |
| Produtor real MY | 20 PASS; cinco marcas, sem FIPE, MY ausente/ambíguo/expirado |
| Fronteira factual | 10 grupos PASS; 25 MM multimarcas com replay/outbox, sem mutação financeira |
| Git | Sem conflitos não resolvidos; diff Legacy vazio. diff --check das edições passou; diff --cached --check da união completa aponta whitespace herdado em fixtures, migrations históricas e um componente Web. Corpos SQL capturados foram preservados para manter guards de hash; não declarar o check integral PASS. |

Checks usam Node 22.24.0 temporário, sem dependência adicionada ao repositório. O shim pnpm do host ainda emite warning Node 24; filhos usam Node 22. Skips existentes que dependem de ambiente externo não foram habilitados com credenciais artificiais.

SQL executado em PostgreSQL 17 descartável sem rede. Corpos reais, ACLs e validadores observados foram restaurados sobre fixtures declaradas. Transições de autoridade e tokens são fixtures. Não são recibos de provedor, execução operacional QA ou homologação dos cinco binários.

Recibos: [execução/financeiro](receipts/planner-v2-m42a3-execution-postgres.json), [regressões](receipts/planner-v2-m42a3-regression-postgres.json), [metadados](receipts/planner-v2-m42a3-metadata.json), [MY](receipts/planner-v2-m42a3-my-options.json), [fatos](receipts/planner-v2-m42a3-facts.json), [ACL](receipts/planner-v2-m42a3-intake-role-contract.json).

[Recibo consolidado de CI](receipts/planner-v2-m42a3-ci.json) registra hashes dos logs e resultados. Os logs completos permanecem locais no worktree, sem credenciais de provedor.

## QA real: somente leitura

[Comparação baseline/final](receipts/planner-v2-m42a3-qa-read-only.json): baseline 01/01/2027 00:58Z; leitura 03:10Z.

| Invariante | Antes → depois |
| --- | --- |
| Autoridade | V1/1/revision 1 → igual |
| Política 701 | hash f26160bda3d7b48fdaa3f23a174b2f32 → igual |
| Produtos | hash a11c3ff9c1fa3e7d352eced512c03123 → igual |
| Reservas | 86; hash 07eb3c323de5b8023a7c610703b945ee → igual |
| UNKNOWN | 16 → 16 |
| Binding / lease / dispatch receipt V2 | 0 / 0 / 0 → igual |
| Roots / drift | 96 / 0 → igual |
| Drift projeção | 0 → 0 |
| Obrigações | 586 → 588, atividade natural V1 |
| Eventos pendentes | 0 → 97; não declarar fronteira zerada |

Worker V1 continua reconciliando: frames concluídos 03:06Z e 03:09Z consumiram 67 e 55 eventos, com frontierPending=0 no snapshot e executionAuthorized=false. Novos fatos chegaram durante os ciclos; STAGING na leitura não comprova perda, nem permite desconsiderar pendentes.

Leitura protegida 03:13Z: guarda aa2550aa103ddfb5b358548255ba07f4, 16 UNKNOWN e sete handoffs desabilitados. Política preservada: SUPERVISED, cinco marcas ON/Ford OFF, Watcher ON/autoRun OFF/4x, Generation Classifier OFF; USD 0,10/dia, USD 10/mês, concorrência um. Sem reset ou UNKNOWN convertido em zero.

SHAs implantados confirmados por leitura Railway, sem deploy neste marco:

| Serviço | SHA implantado — não certificado para rollback em epoch novo |
| --- | --- |
| Web | 07ac5427f750c586ac86377d63cf149419652ff6 |
| Worker | bf2d805e0ce8b60c0d0c78a2628ac309c0172506 |
| Scheduler | 54471b2cfa40ef15d537f0d94cc99acc9bdb9454 |
| Consumer | 088acc7ad4f4e78a6d0d8b22c3a1a7e07ec5555c |
| AI legado pausado | 25448a1558325e7d65d12bab3ee3e133e2c59415 |

Um commit fonte consolidado pode servir aos cinco candidatos, mas SHA fonte não é digest de imagem nem certificação de execução. Nenhum binário de rollback foi certificado. Perfis futuros exigem BOOTSY_PLANNER_REQUIRE_EXPLICIT=true e autoridade/epoch explícitos. Nunca usar V1/1 fixo como rollback após incremento.

Candidato fonte local: 279f58e2df7878b58c710997ee2dc14c9c230101, comum aos cinco serviços no [manifesto de revisão](receipts/planner-v2-m42a3-candidate-review.json). Digests de imagens e rollback são null/PENDENTE; não substituir por SHAs implantados ou atribuir certificação inexistente.

## Migrations e reversão

Quatro migrations M4.2A.3 locais, ensaiadas, não aplicadas:

- 20270101005801_qa_planner_v2_m42a3_integration.sql — leitura/frame e metadados.
- 20270101010127_qa_planner_v2_m42a3_my_independence.sql — elegibilidade/prova MY.
- 20270101013238_qa_planner_v2_m42a3_fact_boundaries.sql — fronteiras factuais/ACL mínima.
- 20270101023019_qa_planner_v2_m42a3_admitted_recovery.sql — admissões imutáveis.

Migrations anteriores portadas são histórico de dependências; não reaplicar a lista inteira em QA. Aplicação futura exige comparar migration history, hashes e ACLs.

Nada deste marco foi implantado: não existe reversão de banco a executar. Reversão local é abandonar o candidato isolado, preservando worktrees originais. Rollback operacional após corte continua bloqueado por C4. Não restaurar catálogo/finanças por snapshot, reduzir epoch ou liberar UNKNOWN.

## Pendências obrigatórias

1. Ensaiar ciclo completo do Worker e nove contratos com adapters completos; persistir/reconciliar budget negado e recuperação.
   O seletor next_ready ainda conserva a condição legada por ordinal de admissão em retries. Reconciliar essa condição com contagem de leases executadas e cancelamentos comprovados, e testar o seletor junto da fábrica. Os quatro cancelamentos já ensaiados comprovam a fábrica, não essa progressão autônoma integral.
2. Propor/versionar análise Watcher pré-candidato sem outro Planner/Worker ou AI legado.
3. Preservar intenções manuais FIPE/fontes e recibos/polling, sem job V1 não vinculado em V2.
4. Homologar cinco serviços completos com roles reais e fatos durante DRAINING.
5. Fechar imagens/rollback por digest e ensaiar CAS administrativo real, drenagem, settlement e V1 em epoch novo.
6. Resolver ou aceitar formalmente dívida de formatação da baseline; repetir checks nos artefatos finais.
7. Observar fronteira natural completa antes do aceite operacional, sem calls pagas artificiais.

**Não solicitar aprovação M4.2B enquanto houver bloqueios. Nenhuma troca de autoridade executada.**
