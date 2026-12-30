# Sprint 28: autonomia e cobertura em QA — 30/12/2026

Política 701 preservada: SUPERVISED, cinco marcas ON, Ford OFF, Generation Classifier OFF, Watcher ON com autoRun=false e frequência 4. Hash c704e2d3a7b96dcb102e15304db660e8. Projeto Railway Compra Car QA ebeddc5e-bb68-4fce-96b3-a43bb9e4d387; seu ambiente interno chama-se production. Supabase QA shfsjyjxmgwnlexmdkcs. O projeto separado Production e a pasta Legacy não foram alterados.

## Resultado e limite de aceite

As causas compartilhadas de agenda, sinal de alteração, checkpoint, dependência artificial FIPE e classificação/cooldown de rate limit foram corrigidas. A leitura de cobertura inclui os produtos sem MMV, sem gravar findings ou alterar estados canônicos. A auditoria não comprovou enriquecimento novo dos 52 produtos: as contagens abaixo permanecem abertas. Não há aceite integral da cadeia autônoma enquanto a análise Watcher não usar o preflight financeiro global e a próxima janela natural não produzir recibos de coleta, análise e encaminhamento.

Não houve disparo manual pago. Testes SQL usam tabelas reais em transação invisível aos Workers e rollback integral; isso prova integração transacional, não execução externa ou enriquecimento.

## Linha de base e depois

| Marca | Ativos | Sem MMV antes → depois | MMV sem FIPE confirmada | Sem MY ativo, todos | Sem preço publicado | Sem registro de cobertura Spec |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| BAIC | 2 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 |
| GWM | 10 | 2 → 2 | 7 → 7 | 9 → 9 | 5 → 5 | 10 → 10 |
| JEEP | 22 | 6 → 6 | 13 → 13 | 19 → 19 | 6 → 6 | 20 → 20 |
| KIA | 2 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 | 0 → 0 |
| VOLKSWAGEN | 16 | 0 → 0 | 6 → 6 | 7 → 7 | 9 → 9 | 16 → 16 |
| Total | 52 | 8 → 8 | 26 → 26 | 35 → 35 | 20 → 20 | 46 → 46 |

A referência anterior de 27 sem MY usa os 44 produtos com MMV. Sobre os 52 ativos, são 35: os mesmos 27 mais oito sem MMV. Há sete produtos sem MM canônico registrado: Tank e seis Renegade. Não se cria MM/MMV a partir de seu texto legado sem prova comercial.

Há 31 preços disponíveis na projeção vigente: 21 lacunas atuais, contra 20 sem qualquer preço publicado. Compass 616 tem publicações 2040/2041, mas períodos efetivos terminam em 30/06/2025 e 28/07/2026; ambos UNAVAILABLE. Registros preservados, sem republicação.

Spec: 51 produtos têm algum valor, seis têm registro de cobertura; quatro CONFIRMED com motivo PARTIAL_OFFICIAL_VERSION_FEATURES (BAIC e Kia), dois PENDING_REVIEW (Jeep), 46 sem registro. Portanto 48 não têm cobertura confirmada registrada; os quatro confirmados também são parciais. Não há base para declarar 100% de preenchimento aplicável.

Detalhe de todos os produtos, lacunas e ação manual: [autonomy-products-qa.md](autonomy-products-qa.md). Dados reproduzíveis e referências de jobs: [autonomy-coverage-qa-receipt.json](autonomy-coverage-qa-receipt.json). Consulta independente: supabase/tests/autonomy_coverage_audit.sql.

## Watcher: cron saudável não prova ingestão

Histórico persistido: Watcher estava OFF nas políticas posteriores a 14/12, inclusive 696 de 25/12. ON foi escolhido em 700 às 18:36:07 UTC de 30/12; 701 às 18:36:16 definiu autoRun=false, 4x/dia, hora 00. Não atribuir toda a interrupção a falha do cron.

Semântica confirmada em qa_s28e_sync/next/tick/open: autoRun=true libera execução entre janelas; false exige janela programada válida. Frequência e hora usam America/Sao_Paulo. Quatro janelas: 00h, 06h, 12h e 18h locais. Próxima da configuração atual: 30/12 21:00 UTC, 18:00 local.

Divergências adicionais encontradas: Scheduler usava duas janelas UTC antigas e ignorava a agenda atual; Consumer exigia coincidência com janela histórica que já expirou. Foram admitidos oito jobs antigos às 18:40/18:45 antes da correção de 18:48. Mantidos para rastreabilidade; seu consumo agora exige admissão atual. O tick admite no máximo uma janela atual e deduplica source/window. Não aplica a frequência nova retroativamente a dezembro.

Recibo real de cron 19:00:19 UTC: enqueueEnabled=true, WAITING_SCHEDULE, policyVersion=701, autoRun=false, frequency=4, inserted=0, nextAt=21:00 UTC, aiCalls=0. Confirma a execução do serviço e a negativa correta fora da janela. Não é recibo de ingestão.

Saúde: STALE_FEED; 374 artigos, 381 revisões, 309 análises completas, 42 propostas observadas, zero handoffs canônicos. Última coleta 14/12, última análise completa 09/12. A saúde mantém freshness, fila, análises, candidatos e handoffs; agora também expõe agenda e bloqueio financeiro da análise.

watcher-ai-worker permanece no build 25448a15, com WATCHER_AI_AUTOMATION_ENABLED=false imposto no start e sem loop de consumo. Seu claim legado admite até 20 × US$0,05/dia (US$1), incompatível com US$0,10/dia global. Não foi ativado. PENDENTE: integrar análise ao mesmo preflight, reservas, atribuição de custo real e UNKNOWN antes de habilitar execução. O custo pós-chamada do código antigo não equivale a reserva prévia.

RSS atual não reconstrói notícias históricas perdidas. Propostas históricas recuperadas permanecem observações humanas; não inventar identidades nem declarar cobertura temporal completa.

## Matriz de decisões compartilhadas

| Ponto | Antes | Depois | Proteção mantida |
| --- | --- | --- | --- |
| Watcher agenda/claim | Dois horários antigos e janela histórica incompatível | WATCHER_SCHEDULE_V2 comum, frequência/hora local, janela não expirada | ON, autoRun, modo, marca, dedupe, exclusão global |
| MM, preço, Spec e snapshot alterados | Ausência no sinal histórico MMV | Trigger privado invalida checkpoint por marca | Nenhum efeito de publicação ou evidência automática |
| Checkpoint global | Outra marca podia conservar o mesmo hash e causar retorno antecipado | Revisões incluem max(changed_at) do sinal de entrada | LIMIT, isolamento e claim/preflight existentes |
| Price/Spec | FIPE_REQUIRED mesmo com MMV/MY canônicos | FIPE deixa de ser pré-requisito artificial | Identidade/MY ativos, fonte, revisão, preço/Spec independentes |
| FIPE 429 | Infraestrutura genérica, retry curto por job | SOURCE_UNAVAILABLE, Retry-After limitado, pausa compartilhada entre marcas | Sem retry HTTP imediato, sem nova permissão paga |
| Visibilidade de produtos | Matriz começava por MMV e omitia oito produtos | Projeção somente leitura de todos os ativos habilitados | ACL service_role, QA/auth na aplicação, limite 200, nenhuma gravação |
| Revisões | Contrato reconciliado já implantado | Contrato ao vivo auditado; não modificado | Integridade, decisões, arquivo e validações intactos |

O cooldown lê o recibo de falha de FIPE e retry_at; vale para todas as marcas. Default de uma hora sem Retry-After, limite de um minuto a 24 horas, uma chamada diante de 429. Não reclassifica nem apaga falhas históricas. A admissão financeira nunca é concedida por esse mecanismo.

## Efetividade por agente

| Agente | Alvos/cobertura atual | Processamento comprovado | Resolvidos/enriquecidos neste trabalho | Bloqueio e retomada |
| --- | --- | --- | ---: | --- |
| Watcher | Uma fonte agendada; 381 revisões observadas | 309 análises históricas, cron com negativa real fora da janela | 0 | Próxima janela 21 UTC; IA exige integração financeira; histórico precisa arquivo |
| MM/MMV | 52 produtos; 44 vinculados, oito lacunas | Oito recibos de reconciliação: sete AWAITING_SOURCE, um REVIEW_REQUIRED | 0 | Sete sem identidade oficial; Ora EV58/BEV58 requer decisão humana. Retomada programada 21 UTC ou nova prova/manual |
| FIPE | 44 produtos com MMV; 18 mapeamentos confirmados, 26 lacunas | Últimos sete dias: 270 jobs, 213 COMPLETED, 57 FAILED por rate limit; alvos por marca no JSON | 0 | Retomada sob agenda/cooldown; Parallelum secundária, referência oficial pode complementar |
| MY | 17 vínculos ativos; 35 lacunas totais | Recibos de PRODUCT_YEAR no JSON; a contagem de jobs não comprova ano aplicado | 0 | MMV/evidência literal de MY/decisão; não inferir MY de produto ativo |
| Price | 31 atuais, 21 lacunas; sete dessas já têm MY canônico | Recibos por marca no JSON; observações repetidas não são publicação nova | 0 | Fonte oficial por versão/MY/vigência; investigação da fonte não depende de Spec |
| Spec | 17 identidades/MYs prontos para investigar fonte; 35 dependem de identidade/MY | 61 jobs históricos com SOURCE_OUTCOME_RECORDED; 17 estados atuais AWAITING_SOURCE | 0 | Falta snapshot oficial aplicável; campos parciais e pendências visíveis, intervenção no cadastro existente |

As 213 conclusões FIPE e 61 conclusões Spec não são apresentadas como êxito. O JSON separa jobs, recibos de run, alvos distintos endereçados e resultados canônicos atuais. Não é possível atribuir todos os valores legados a processamento recente sem proveniência adicional.

Auditoria ao vivo das entidades já acompanhadas por readiness: 24 MY e 22 Price INVESTIGATING; três FIPE findings são delegados ao candidato, um MMV HUMAN; quatro decisões mantidas. Não havia candidato FIPE PENDING/DEFER nem caso de validade Spec ativo nessa consulta. Nenhuma aprovação habilitada para evidência insuficiente. Novos casos podem surgir após a captura; usar contrato ao vivo, não este relatório como cache operacional.

## Validação e segurança

supabase/tests/autonomy_shared_progression.sql passou em QA com rollback: nega enfileiramento/claim fora da janela, admite janela válida, deduplica replay, recusa janela expirada mesmo com scanned_at recente, verifica quatro horários locais, MMV/FIPE/MY/preço despertam as cinco marcas, mudança de preço altera ambos checkpoints, 429 BAIC bloqueia GWM, Retry-After preservado e projeção/ACL de cobertura corretas. Não foram criados MYs fictícios nem publicações de teste; as transições MY reutilizam registros/evidências existentes. Uma criação de MY inédito e a cadeia externa completa continuam sem comprovação operacional neste trabalho.

O rollback guardado foi ensaiado integralmente em transação e desfeito. Exige coordenação de binários e desativação do enfileiramento no serviço antes de restaurar contratos antigos; não altera política ou dados. Guarda hashes de funções para não sobrescrever alterações paralelas. Arquivo: supabase/rollback/qa_autonomy_shared_progression.sql.

Testes dirigidos FIPE/falhas passaram (14); UI de cobertura/saúde passou (3). Todos os guardas do build atual do Worker e typechecks dirigidos passaram. pnpm typecheck e pnpm build globais passaram antes da projeção Web final; a versão final está em verificação/deploy. pnpm lint, pnpm test e pnpm format:check foram executados e falharam em problemas existentes fora dos arquivos alterados: Worker/core lint sete erros; teste global 13 falhas e sete erros de infraestrutura; Web/core teste global 11 falhas e um erro; format Worker 403 arquivos, Web 220. Ambiente local Node24, repositório exige Node22. Resultados finais/release são registrados abaixo quando disponíveis.

Os primeiros ensaios SQL detectaram proteção de preço publicado, dedupe de preço/job, conclusão de job e uma ambiguidade de alias da fixture. Fixtures foram corrigidas; nenhuma constraint foi relaxada. O primeiro Vitest sem escalonamento não iniciou subprocesso (EPERM); a execução permitida passou. Não declarar esse primeiro ensaio como teste executado.

Finanças da captura: zero reservas e US$0 de custo novo desde 18:44 UTC, 16 UNKNOWN preservadas, exposição histórica US$18,451894. Essa soma não é usada como prova de bloqueio de um orçamento específico: o preflight real continua responsável por sua atribuição. Sondagem somente leitura de US$0,01/2200 bytes retornou ELIGIBLE para Price/Spec/MY e TOKEN_LIMIT para Watcher; não representa reserva nem autorização de execução. Não houve ajuste de budgets ou autorização legada.

## Migrations e rollout

20261230184847_qa_watcher_schedule_semantics; 20261230185838_qa_autonomy_shared_progression; 20261230190439_qa_autonomy_checkpoint_input_revision; 20261230191215_qa_autonomy_coverage_projection; 20261230191416_qa_autonomy_schedule_window_bounds. Aplicadas somente em QA, com nomes locais reconciliados ao journal real.

Web e Worker divergentes foram comparados antes da edição; alterações em worktrees isoladas e branches fix/qa-autonomy-coverage-web e fix/qa-autonomy-coverage-audit. Não se mescla toda a árvore divergente para publicar uma correção. Scheduler e Consumer preservam binários/configuração; usam o novo contrato SQL. Nenhuma rota nova de dispatch, novo Worker isolado ou job pago manual.

PENDENTE operacional: coleta natural das 18h locais, integração financeira da IA Watcher, ingestão/análise/candidato/handoff real, evidências faltantes dos 52 produtos, MY inédito e enriquecimento comprovado nas cinco marcas. Não solicitar aprovação por job para contornar esses bloqueios.
## Recibos finais de release — 19:31 UTC

Worker 03702f24755a9ed9878d1b919cfbc25b611233a1: deployment 285e91d1-d8af-4355-bd4e-2223b910ad3c SUCCESS. Boot real com modo SUPERVISED/gate=true/providerAttempts=0; polling após o boot aproximadamente 1,9–2,1s, claimedJobs=0. AUTHORIZATION_REQUIRED no recibo de boot é a negativa esperada da sonda DEPLOYMENT_WORKER sem job; não comprova exigência de aprovação humana por produto. Nenhum 57014 na amostra pós-boot; não extrapolar para todas as janelas.

Web 07ac5427f750c586ac86377d63cf149419652ff6: deployment ff031db2-fb51-44f3-a90c-8e4f05fb27ac SUCCESS. Boot QA_FLIGHT_START revision=701 mode=SUPERVISED paused=false; Next ready em 473ms; GET /api/health retornou status=ok. Mantidos os guardas anteriores e acrescentados os testes novos ao build de QA.

36 comandos do guarda atual do Worker passaram. 25 guardas locais da Web passaram; pnpm typecheck final passou nos nove pacotes e pnpm build final passou. Lint dirigido dos arquivos alterados passou, inclusive transporte FIPE; arquivos novos/documentos verificados por Prettier passaram. As falhas dos três checks globais descritas acima continuam registradas, sem serem mascaradas.

Consumer real às 19:31:01 UTC: IDLE, compatível com a negativa de agenda fora da janela. RSS público consultado somente para disponibilidade a partir do ambiente local: HTTP200, application/rss+xml, 13.725 caracteres e 20 itens. Não houve ingestão, claim nem IA nessa verificação; ela não comprova conectividade a partir do container Railway.

Comparação final às 19:30 UTC: todos os hashes protegidos iguais aos anteriores (produtos, MMVs, MYs, FIPE, specs, preços publicados, arquivo e política); 16 UNKNOWN. Zero reservas novas e custo novo zero desde 18:44 UTC. Supabase não apresentou issue crítica nas verificações completas de segurança, performance e saúde.

Recibos estruturados: [autonomy-release-qa-receipt.json](autonomy-release-qa-receipt.json). As branches receberam um commit posterior somente de documentação; os SHAs de binários acima são os efetivamente implantados. Fonte configurada anteriormente e seu rollback foram preservados; deploys foram explícitos por SHA. O start da Web exige o SHA deste release, que deve ser ajustado de forma coordenada em qualquer rollout futuro.

Permanece sem aceite integral: análise Watcher com financeiro global, próxima coleta natural às 21 UTC e cadeia externa com enriquecimento nas cinco marcas. As correções não fabricam esses resultados nem habilitam publicação.
## Fechamento do acesso financeiro legado

Migration adicional 20261230193532_qa_watcher_ai_financial_fail_closed aplicada somente em QA. O claim de IA Watcher agora recusa execução mesmo dentro de uma janela válida: o adaptador antigo não faz reserva atômica sob o orçamento global. A proteção não depende apenas de WATCHER_AI_AUTOMATION_ENABLED=false no serviço. Nenhum job/análise/decisão/reserva anterior foi alterado; a coleta RSS mantém sua autorização independente.

O teste SQL final comprovou janela admitida para coleta e zero claims/novos jobs de IA sem preflight global. Regressão das cinco marcas, pausa FIPE e ensaio do rollback atualizado passaram novamente com rollback. Hashes protegidos continuam idênticos. A função publica diagnóstico interno WATCHER_AI_BLOCKED_GLOBAL_FINANCIAL_ADAPTER_REQUIRED; a UX já apresenta o motivo em linguagem administrativa. Não há pedido de aprovação por job como substituto da implementação financeira.

Recibo: [autonomy-watcher-financial-guard-qa.json](autonomy-watcher-financial-guard-qa.json). Continua PENDENTE a integração financeira que permitirá investigações autorizadas. Esta recusa explícita não equivale à recuperação da análise nem ao aceite completo de autonomia.
