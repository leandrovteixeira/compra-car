# Watcher e cadastro incremental — QA

## Diagnóstico real

O Scheduler executa, com `WATCHER_SCHEDULER_ENQUEUE_ENABLED=true` confirmado pelos logs estruturados. O resultado era `POLICY_OR_WINDOW_NOT_ADMITTED`, não falha do cron. A função legada exige uma janela WATCHER em `qa_s28e_windows`; não existe nenhuma porque a política 696 mantém WATCHER=false. A versão antiga do serviço de AI tem automação forçada a false e não pode ser simplesmente ativada sem compatibilizar sua admissão financeira. O Consumer está em outra branch histórica. Esses estados foram comparados aos commits efetivos/configurações antes da mudança.

Baseline: 97 jobs COMPLETED, último em 14/12/2026 às 11:03Z; 374 notícias, 381 revisões; 309 análises concluídas e 39 falhas. Nenhum candidato materializado. Não se considera um cron vivo ou um resultado COMPLETED antigo como saúde da cadeia.

## Implementação

Cadastro de Modelos existente: salvar marca/modelo isoladamente; salvar MMV sem MY; adicionar depois MY/produto privado pelo fluxo existente. O serviço usa `qa_canonical_identity_apply` com ENSURE, ator autenticado e commandId idempotente. O backend já marca o Planner para reconciliação em cada escrita. Links em Modelos e identidades preenchem a próxima etapa. A consulta FIPE assistida existente é reutilizada no editor; sua confirmação continua dependendo da validação e revisão existentes. Uma entrada manual de MY não é transformada em comprovação documental oficial.

O autocomplete compartilhado aceita um escopo opcional de marca. O grid de preço passa a marca selecionada, e Carregar versões inclui ativos privados. Trocar marca pede confirmação antes de limpar linhas não salvas. Nenhuma leitura, filtro ou carregamento altera visibilidade, publica veículo ou grava preço. Outros seletores sem escopo explícito conservam seu comportamento. Arcfox PRO1296/MAX1297 continuam privados, com preços publicados 2808/2809 de R$129900/R$139900 e vigência até 31/12/2026.

Watcher: migration `20261230172146_qa_watcher_recovery_contract` adiciona saúde compartilhada, recibo de Scheduler e retomada limitada, sem alterar funções de validação existentes. O novo contrato exige o switch atual e respeita pausa; deduplica por fonte/janela e admite no máximo quatro janelas por tick. O cron verifica a retomada a cada cinco minutos, mantendo duas janelas de fonte por dia (11/23UTC). Coleta não autoriza AI paga. O caminho legado é mantido para compatibilidade e rollback.

A recuperação histórica reaproveitou análises concluídas sobre revisões atuais, com nomes e trechos literais, mercado BR e ausência de incerteza. Resultado real: 42 propostas OBSERVED, 50 evidências MENTION, zero identidades canônicas e zero chamadas pagas. O replay criou zero propostas/evidências adicionais. Eventuais versões comerciais ficam como propostas na evidência, nunca como MMVs inventados. Tudo depende de validação humana. Candidatos reconhecidos reutilizam identidades existentes por meio do contrato canônico.

As migrations complementares 20261230174823 e 20261230175314 ligam conclusões futuras de análise à mesma recuperação. Erro de projeção preserva a análise concluída e registra pendência observável, ordenada pelo recibo mais recente. O teste de ciclo admitido passou integralmente em transação revertida, com uma política de fixture sem efeito fora da transação. Não houve ativação real de WATCHER, HTTP nem execução paga nesse teste.

Saúde do Watcher considera freshness da coleta e análise, notícias, revisões, propostas e vínculos encaminhados. Com WATCHER=false, mostra bloqueio e condição de recuperação, sem sinal verde por heartbeat antigo.

## Pendências explícitas

Foi solicitada decisão ao usuário: preservar 696 integralmente ou autorizar uma revisão restrita para ligar WATCHER. Enquanto não houver resposta, 696 é preservada e não se enfileira nem se executa AI contrariando o switch. A AI legada continua desligada; não foi presumida compatibilidade com as reservas e a concorrência globais. A retomada integral Scheduler→AI→Planner depende dessa decisão e da admissão financeira válida. Não há dispensa de preflight.

O feed corrente não comprova cobertura histórica de todas as notícias das janelas perdidas. O contrato registra `CURRENT_FEED_ONLY`; notícias já armazenadas são recuperáveis, conteúdo ausente exige fonte histórica autorizada. Não são fabricadas notícias ou análises. Inspeção visual interativa permanece pendente pelo helper de desktop indisponível; os componentes são cobertos por renderização e testes.

## ACL e resultado dos checks

A migration `20261230173454_qa_incremental_identity_entry` expõe somente a fachada privada `qa_register_incremental_identity`. O serviço canônico interno continua sem EXECUTE para service_role; authenticated não executa a fachada. A chamada real sob service_role passou em transação com rollback. O client envia somente identidade, ator da sessão e commandId; não escolhe ação nem origem.

Web: typecheck 9/9 e build passaram, assim como os 25 comandos da cadeia completa de guards. Adapter canônico: quatro testes. Backlog global: lint com 55 avisos preexistentes; core com 1145 testes aprovados e nove falhas fora do escopo (incluindo timeouts); formatador com 218 arquivos fora do padrão. Lint dirigido encontrou apenas quatro avisos preexistentes de img nos componentes reutilizados, zero erros. Formatação dos arquivos alterados passou. Scheduler: typecheck e build globais passaram; core com 1324 aprovados/oito falhas e formatação com 233 arquivos de backlog. Não são declarados como sucesso os checks globais que falharam.

## Validação e rollback

Publicado em QA: Web `fffffa398140ce2cff788bf030447d00f276573b`, deployment `4640ba9a-008c-41d6-ae91-9cdbd4c4c770` SUCCESS e healthcheck OK; Scheduler `54471b2cfa40ef15d537f0d94cc99acc9bdb9454`, deployment `c79bf095-ac4b-49ac-b706-0a58c9f7da30` SUCCESS. Execução natural em 30/12 às 17:50:35UTC registrou BLOCKED_AGENT_DISABLED, inserted=0 e aiCalls=0. A retomada real de coleta/AI não é declarada concluída enquanto a política mantiver WATCHER=false. Arcfox preservado integralmente e zero novas reservas/despesa no intervalo financeiro auditado. Recibo: `watcher-incremental-qa-receipt.json`.

SQL real em QA com rollback: MM, MMV sem MY, idempotência, dedupe, produto privado posterior, sinal de reconciliação e preservação de preço/política. Web dirigido: 38 testes de cadastro/seletor/compatibilidade e 13 de saúde/entrada/escopo passaram; adapter canônico: três testes; Scheduler: 19 testes. Typecheck do monorepo passou 9/9. Comandos globais lint/test/format/build executados; falhas preexistentes e recibos finais serão registrados no recibo deste marco.

Rollback: Web anterior `9e738980e21d152c94be376c769d5ff8e17e2118`; Scheduler anterior `6e013db44b512987d8befcd81d232ea1a3832823`, cron `0 11,23 * * *`, start sem `WATCHER_SCHEDULER_CONTRACT`. Depois, se necessário, rollback SQL com guarda de hashes. Propostas históricas, evidências e recibos são preservados. Production e Legacy intocados.
