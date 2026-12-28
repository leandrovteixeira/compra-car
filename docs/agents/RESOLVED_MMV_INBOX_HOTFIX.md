# QA hotfix — findings MMV já resolvidos

A obrigação antiga de Ora 5 BEV permanecia ativa apesar do LINK aplicado ao cadastro
1173 como BEV58. A consulta antiga verificava decisões somente pelo finding de
origem e ignorava findings anteriores equivalentes do mesmo produto. Um segundo
caminho usava vínculo + MY como resolução genérica, sem a prova da obrigação.

## Correção

- Projeção compartilhada somente leitura cruza decisão LINK/CREATE, caso aprovado,
  evento de aplicação, fingerprint de origem, vínculo e identidade atual do produto.
- Para reconciliar um finding anterior, exige mesma obrigação LEGACY_PRODUCT_IDENTITY_GAP,
  produto, marca/modelo/MY, revisão/motivo/candidato/contexto equivalentes, observação
  anterior à decisão e evidências contidas na decisão aplicada (URL/fingerprint/trecho).
  O rótulo antigo armazenado pode ter sido corrigido de BEV para BEV58.
- Finding posterior, evidência nova, candidato/contexto diferente, outra obrigação
  ou outro produto não herda essa resolução. Vínculo preenchido isoladamente não basta.
- REJECT vale somente para o finding/fingerprint/escopo decidido; não se propaga a
  outras obrigações. O arquivo mantém prioridade na projeção.
- A fila usa os estados conferidos antes de contar e filtrar. Recibos antigos de
  agent_operator_mmv_links não resolvem lacunas legadas sem essa prova.
- Após LINK/CREATE/REJECT ou revisão já encerrada, o cliente atualiza a página inteira,
  fecha o detalhe resolvido e recalcula lista/contadores. BroadcastChannel invalida
  a outra aba, sem dados de identidade nem comandos de escrita; foco é o fallback.
  Uma aba com outro caso independente aberto não é fechada pela notificação remota.
- Detalhes aprovados/rejeitados continuam consultáveis nos filtros apropriados;
  apenas o detalhe aberto enquanto aguardava fecha quando seu estado muda.

Não houve DML em produtos, MMVs, Specs, preços, MYs, evidências ou decisões originais.
A migração só adiciona funções de leitura, um índice e ajusta qa_review_state.
Histórico e obrigações independentes foram preservados.

## Evidência real QA

Produto 1173 conserva MMV 5295d751-b3a7-49f8-9f7b-e0a019bddf34, MY2027 e 151 Specs.
Decisão LINK 18e9a8e5-1d5e-4f60-b6ce-01af7e438ac9 permanece a original do operador.

- Finding antigo 43003708-0fac-45e5-8402-6c43d9d916aa: RESOLVED / APPROVED.
- Finding BEV58 2e84e5ba-c07e-4828-a422-4ab0f20cfcbd: RESOLVED.
- Consulta real da projeção operacional: **zero linhas ACTIVE para ambos**.
- Duas requisições HTTPS simultâneas retornaram os mesmos dois estados APPROVED,
  sem repetir LINK nem criar produto/MMV.
- Todos os checksums de qa_review_archive_snapshot iguais ao preflight.
- Arquivo checksum 134d32179e1ed3a1d66cf4f8105cf87e preservado.

Recibos: resolved-inbox-preflight.json, resolved-inbox-applied-audit.json,
resolved-inbox-concurrent-read.json e resolved-inbox-database-regression.json.
A leitura real QA está separada dos testes com fixtures revertidas.

## Regressões e checks

- Web: 5 arquivos / 18 testes aprovados; loader completo com contadores/filtros,
  BEV/BEV58, outra obrigação/produto, APPROVED/REJECTED, refresh repetido e duas abas.
- Adapter: 3 arquivos / 9 testes aprovados; batches de 100, IDs únicos,
  respostas inválidas recusadas e leituras concorrentes idempotentes.
- SQL: PASS com rollback; contexto/evidência nova permanecem ACTIVE mesmo com
  contexto genérico marcado como resolvido; CREATE e REJECT projetados corretamente;
  fonte arquivada intacta. Fixtures copiam somente findings/recibos em transação
  revertida. Não escrevem produtos nem MMVs.
- pnpm typecheck: 9 tarefas aprovadas; pnpm build: aprovado.
- Lint focal aprovado. pnpm lint executado: 55 warnings existentes, zero errors,
  mas o limite de warnings deixa o check geral vermelho.
- pnpm test executado: 1125 aprovados / 8 falhas (seis conhecidas e dois timeouts
  de Domain Mapping). Não se declara a suíte geral verde.
- pnpm format:check executado: 222 arquivos com divergências gerais. Arquivos deste
  hotfix foram formatados. Node local 24.18 diverge do engines 22.x.

## Publicação e conferência

Somente projeto Railway QA ebeddc5e-bb68-4fce-96b3-a43bb9e4d387 e Supabase QA
shfsjyjxmgwnlexmdkcs. Ambiente Railway interno chamado production é o ambiente desse
projeto QA, não o projeto de Production. Worker e política 696 são mantidos.

Na sessão autenticada, atualizar a fila AGUARDANDO: o finding antigo não deve
aparecer. Uma aba antiga deve sincronizar ao receber a notificação ou recuperar
foco. Abrir o cadastro 1173 apenas para conferir o vínculo e as 151 Specs;
**não refazer a vinculação**. Histórico mantém os registros originais.

Inspeção visual autenticada permanece PENDENTE por indisponibilidade do navegador
conectado. A verificação real de dados/projeção e as leituras HTTPS foram executadas;
não são apresentadas como inspeção visual.

Reversão sem apagar dados: repinar Web bc76410f e restaurar a definição anterior
de qa_review_state em migração auditada. Funções/índice de leitura podem permanecer.
Nenhum reset de fila, mudança de política, job pago ou alteração de Production/Legacy.

## Post-deploy

Web 6534f7b6 / deployment ac366e59: SUCCESS. Saúde 200, /admin/agents sem sessão
retorna 307/login. Startup confirma Flight 696 SUPERVISED. Build Railway preservou
os checks anteriores e executou as novas regressões.

Auditoria posterior: zero findings-alvo ativos, MMV e MY2027 preservados, 151 Specs,
decisão LINK original idêntica e todos os checksums do preflight iguais.
A abertura do contexto antigo foi recusada como já resolvida, sem enviar comando
LINK — cobre o caso de uma aba antiga. Recibo: resolved-inbox-deployment.json.
Recarregar a página uma vez carrega o hotfix; futuras decisões e Atualizar revisão
invalidam a fila inteira. Inspeção visual autenticada continua PENDENTE.
