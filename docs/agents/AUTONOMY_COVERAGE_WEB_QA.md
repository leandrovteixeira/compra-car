# Cobertura e agenda operacional — QA 30/12/2026

Política 701 preservada. Catálogo inclui uma leitura recolhida dos produtos ativos das cinco marcas habilitadas, inclusive os oito sem MMV e os produtos sem MY canônico. Exibe identidade, lacunas atuais, valores Spec preenchidos/confirmados/pendentes, próxima avaliação programada em São Paulo e acesso ao cadastro existente. Não cria findings, decisões, identidades, produtos ou preços. Specs parciais não aparecem como cobertura completa. Se a leitura falhar, a limitação fica explícita; não há fallback para uma lista vazia que esconda produtos.

RPC privado qa_autonomy_coverage, adapter-supabase e aplicação protegida por QA + agents/write. Limite 200 antes da projeção, total/truncamento explícitos. Somente leitura; política define o escopo. Layout de Revisões e estados canônicos não foram alterados. A matriz de MMV existente permanece.

Card Watcher mostra frequência, horário local e próxima janela. autoRun=false é somente execução dentro da janela; não equivale a desligar a agenda. A saúde continua STALE_FEED enquanto não houver ingestão real. O bloqueio da análise legada por incompatibilidade financeira fica visível. Não ativar o antigo limite próprio US$1/dia como se cumprisse US$0,10 global.

Teste de renderização comprova visibilidade de produto sem MMV, preço publicado indisponível, Spec parcial e acesso ao cadastro, sem ações de publicação; teste de saúde usa estado reconciliado. Ambos passaram (três testes). typecheck/build finais e deploy serão registrados após conclusão. Lint/test/format globais foram executados com falhas preexistentes fora da alteração; detalhes no relatório de auditoria. Helper de desktop indisponível nesta sessão: não houve validação visual por navegador.

Relatório de banco, dados por produto, causas raiz, recibos e rollback: [AUTONOMY_COVERAGE_QA.md](https://github.com/leandrovteixeira/compra-car/blob/fix/qa-autonomy-coverage-audit/docs/agents/AUTONOMY_COVERAGE_QA.md). A captura confirma 52 ativos, oito sem MMV, 26 MMVs sem FIPE, 35 sem MY total (27 entre vinculados), 20 sem preço publicado/21 sem vigente e 46 sem registro Spec. As contagens não foram artificialmente reduzidas.

PENDENTE: coleta/análise/handoff na próxima janela natural, integração financeira da IA Watcher e enriquecimento externo comprovado nas cinco marcas. Rollback Web: reimplantar fffffa398140ce2cff788bf030447d00f276573b e restaurar seu startCommand com o mesmo guard de SHA. Coordenar rollback SQL; não alterar política, catálogo, arquivo ou finanças. Production e Legacy intocados.
## Release verificado

Web 07ac5427f750c586ac86377d63cf149419652ff6 publicada em QA, deployment ff031db2-fb51-44f3-a90c-8e4f05fb27ac SUCCESS. Boot confirmou política 701/SUPERVISED/paused=false; healthcheck status=ok. Typecheck final dos nove pacotes e build final passaram; 25 guardas locais e lint dirigido passaram. Checks globais lint/test/format continuam com falhas fora do escopo/ambiente já registradas. A checagem inicial do bloco de guardas apenas imprimiu o scriptblock PowerShell; corrigida para invocação efetiva e conjunto executado com sucesso, sem contar a primeira chamada como validação.

Worker 03702f24 também SUCCESS, polling real pós-boot e zero chamadas pagas. Comparação final de política, catálogo, preços, specs e arquivo sem diferenças; 16 UNKNOWN preservadas. Relatório/recibo completos na branch de auditoria. Sem comprovação da próxima janela natural ou da análise Watcher financeiramente integrada; aceite externo permanece pendente.
