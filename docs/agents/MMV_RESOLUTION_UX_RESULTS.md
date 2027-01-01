# Sprint 28 — resolução MMV na revisão (QA)

## Escopo e causa raiz

O drawer anterior usava o contexto congelado do finding e candidatos previamente carregados.
A decisão não oferecia criação inline com vínculo transacional ao produto atual. Isso deixava
o produto 1173 (GWM Ora 5 BEV58 MY2027) sem MMV e mostrava BEV, proposta antiga do agente.

Agora há exatamente duas intenções de decisão: **VINCULAR MMV** e **CRIAR MMV**. A ausência
de decisão mantém a revisão aguardando. Autocomplete existente, busca canônica no servidor,
debounce de 250 ms, cancelamento e descarte de respostas antigas; erros separados de nenhum
resultado. Modelos e configurações incompatíveis não são opções diretamente vinculáveis.

## Decisão técnica e governança

Implementação aditiva em contracts → adapter-supabase → aplicação/rota autenticada → UI.
A rota só funciona em APP_ENV=qa e usa o ator da sessão, nunca ator fornecido pelo cliente.
RPCs SECURITY DEFINER com search_path vazio e acesso exclusivo service_role; tabela de
decisões com RLS, leitura service_role e sem escrita direta. Sem dependências novas.

O contexto relê o produto, separa identidade atual/proposta e inclui token do produto, finding
e evidências. Ao salvar, lock compartilhado com o Planner, lock do finding/produto/identidade,
revalidação pós-lock, dedupe e índice único de marca + modelo + versão comercial. MY fica
fora dessa chave. Alias exige confirmação com evento prévio. Similaridade isolada nunca vincula.
Alterar a versão exige atestado explícito de mesma configuração; possíveis duplicados exigem
confirmação de distinção. Referências oficiais e justificativa são auditadas como confirmação
do operador, sem alegação de comprovação documental automática. Não reescreve rótulos, Specs,
preços ou MY do produto; não fabrica MSRP, alias, votos históricos ou dados técnicos.

Criação/reuso, products.mmv_id, evento, recibo e resolução acontecem na mesma transação.
O idempotency key retorna o recibo anterior e rejeita payload diferente. Checkpoint invalidado
e marca dirty acordam o Planner normal; FIPE/MY/Spec/Price seguem elegibilidade e orçamento.
Isso não confirma FIPE/MY nem executa chamadas pagas durante a decisão.

## Evidências e testes

- Web: 13 testes focados aprovados (contrato HTTP, sessão/origem/QA, dois botões, contexto
  BEV58 vs BEV, autocomplete, exact/alias, incompatibilidade, busca antiga e erros).
- Adapter: 2 testes aprovados (escopo/ator dos RPCs e erros sanitizados).
- SQL: `scripts/agents/test/mmv-resolution-ux-rollback.sql`, homologação controlada aprovada,
  integralmente revertida: CREATE+LINK 1173, alias confirmado em outro MY, duplicado exato,
  versão distinta, stale, idempotência, permissão, evidência obrigatória, falha de banco,
  replanejamento e preservação do arquivo/dados protegidos.
- Recibos: `mmv-resolution-ux-controlled-receipts.json`. UUIDs pertencem a transações revertidas;
  **não são decisões persistidas nem certificação documental do BEV58**.
- `pnpm typecheck`: 9 tarefas aprovadas.
- `pnpm lint`: sem erros; bloqueado por 55 avisos preexistentes (limite zero).
- `pnpm test`: 1124 aprovados e seis falhas preexistentes no core; fluxo focado aprovado.
- `pnpm format:check`: 225 arquivos com problemas preexistentes, mesmo baseline. Novos módulos
  e arquivos de UI/aplicação alterados passaram na checagem focada; export barrel preexistente
  continua no baseline, com somente o export novo adicionado.
- `pnpm build`: tentativa local falhou no download/processamento de fontes Google pelo Next;
  ambiente local Node 24.18.0 diverge do Node 22.x exigido. **Build Railway aprovado**, incluindo
  regressões focadas novas e todos os checks anteriores do comando de build, sem removê-los.

**PENDENTE — validação visual autenticada**, conforme orientação expressa do usuário.
Computer Use retornou “browser access host is unavailable”, sem apps/navegadores disponíveis.
Renderização SSR e testes de contrato não substituem interação visual autenticada.

## Publicação e preservação

QA Supabase: shfsjyjxmgwnlexmdkcs. QA Railway: ebeddc5e-bb68-4fce-96b3-a43bb9e4d387,
Web 65d95a1e-4920-4169-843f-c66aac945a38, ambiente 5a264f14-4d5b-465d-a327-32607dcb698e
(nome interno production deste projeto QA). Não é o projeto de produção.

Migration aplicada: `20261227183835_qa_mmv_resolution_ux.sql`. A migration prévia
`20261227130608_qa_legacy_product_mmv_reconciliation.sql` foi trazida sem alteração para
alinhar a branch Web ao banco QA já migrado; não deve ser reaplicada.
Estado prévio: `mmv-resolution-ux-preflight.json`; posterior: `mmv-resolution-ux-postflight.json`.
Todos os checksums do snapshot e do arquivo permaneceram iguais. Produto 1173 continua sem
mmv_id e com 151 Specs; zero decisões de teste persistidas. Política 696, cinco marcas,
cadência 4x/dia, budgets e ledger preservados. Production, Legacy e binário Worker fora do escopo.

Concorrência: duas requisições HTTPS independentes ao QA se sobrepuseram; uma executou a
decisão real em subtransação revertida e a outra encontrou o lock ocupado. Recibo em
`mmv-resolution-ux-concurrency.json`; runner `scripts/agents/test/mmv-resolution-concurrency.mjs`.
O conector SQL serializava chamadas e não serviu como prova de concorrência; esse ensaio foi
substituído pelo HTTPS. Harness temporário instalado pela migration 20261227184120 e removido
pela 20261227184148. Ausência da função temporária confirmada após o teste.

Hardening final: migration `20261227184625_qa_mmv_resolution_body_style_guard.sql` bloqueia
também divergência conhecida de carroceria e a devolve em diferenças verificáveis. Regressão
SQL completa reexecutada contra as migrations aplicadas: PASS, incluindo rejeição do vínculo
incompatível. Esse complemento é SQL; não altera o binário Web validado.

Web QA **SUCCESS**: deployment `695c0f2e-8728-4c00-8bb2-afecb6741cca`, commit
`c7cf1397a1e490c85bf6de4971895bb9a859ae10`, branch `fix/s28-mmv-resolution-ux`.
Source fixado nesse SHA; novos pushes documentais não disparam publicação. Alterar o source
para publicar outro commit exige atualizar antes o SHA esperado no startup guard.
URL: https://compra-carqa.up.railway.app. `/api/health`: HTTP 200, `{"status":"ok"}`;
endpoint de revisão sem sessão redireciona ao login (307). Container confirmou
`QA_FLIGHT_START revision=696 mode=SUPERVISED paused=false` e Next Ready.
Recibo: `mmv-resolution-ux-deployment.json`. Auditoria final após publicação: todos os
checksums iguais, zero decisões persistidas, zero preços públicos para 1173, função temporária
removida, EXECUTE de commit negado a anon/authenticated e permitido somente a service_role.

Estado Git: implementação isolada em worktree/branch própria; alterações anteriores da raiz
preservadas; nenhuma diferença em Legacy. Documentação, CHANGELOG e AI_CONTEXT sincronizados.
Regressões técnicas aprovadas em homologação controlada; comprovação visual autenticada e
aceite operacional permanecem PENDENTES. Não foi tomada decisão humana persistente sobre a
identidade do Ora 5. Testes automatizados não substituem esses aceites.

## Continuação — regressões e aceite pendente

Nova rodada: **56 testes Web e 15 testes adapter aprovados**, typecheck (9 tarefas) e
`pnpm build` local aprovados. O problema de fontes da primeira tentativa local não se
reproduziu nesta rodada. `pnpm lint` continua bloqueado pelos 55 avisos preexistentes;
`pnpm test`, pelas mesmas seis falhas do core (1124 passaram); `pnpm format:check`, pelos
mesmos 225 arquivos preexistentes. O teste antigo do autocomplete que inspecionava uma
substring do código foi substituído por asserções do HTML renderizado e do campo padrão,
sem alterar o componente. Inclui seleção/limpeza visíveis no HTML e descarte de erro tardio.
Teclado, foco, dropdown e layout na sessão real continuam no roteiro visual, sem comprovação.

A regressão SQL executou CREATE/LINK, exato/alias/possível duplicado, MY independente,
incompatibilidade técnica, stale, idempotência e falha de banco. Agora também executa o
Planner de dependências: FIPE ELIGIBLE, reviewBlocked=false e trabalho MATERIALIZED sob
política 696. Tudo revertido na mesma transação, sem executar provider. MY não foi confirmado;
o avanço operacional FIPE/MY/Spec/Price continua sujeito a evidências e elegibilidade.
Resultado técnico em `mmv-resolution-ux-followup-regression.json`.

A prova concorrente foi ampliada para **dois commits reais ao RPC**, em requisições HTTPS
sobrepostas, com execução serial comprovada por timestamps do servidor e rollback de ambos.
Recibo automatizado: `mmv-resolution-ux-concurrency.json`, marcado visualEvidence=false e
operationalAcceptance=PENDENTE. Primeiro ensaio com espera artificial de 5 s retornou HTTP
500 na segunda requisição; o limite configurado do authenticator é 8 s, menor que a espera
mais execução artificial acumulada do segundo commit. O ensaio com espera de 2 s passou.
Não se apresenta o ensaio
falho como aprovado. Migrations temporárias: 20261227185312/20261227185340 (primeiro ensaio),
20261227185458/20261227185515 (espera curta); ambos os harnesses foram removidos.

Auditoria posterior: zero decisões persistidas, zero duplicados canônicos, produto 1173
com 151 Specs, sem MMV e sem preços, política 696 e arquivo preservados. Recibo consolidado:
`mmv-resolution-ux-followup-audit.json`. Web QA permanece no deployment SUCCESS já publicado,
com source fixado no SHA validado. Esta continuação também corrige o tratamento de revisão
resolvida em outra aba: o adapter traduz o guard exato de revisão inativa para código seguro,
a API retorna 409 e a UI bloqueia nova gravação no formulário obsoleto e atualiza a fila.
Não presume que uma revisão arquivada tenha sido aprovada. Regressões de adapter/HTTP cobrem
a tradução e a mensagem; interação visual permanece PENDENTE.

Deploy da continuação: **SUCCESS**, `e8edcc4c-6fcd-4028-a369-3188b5d914dd`, commit
`25f173557a920b672d4905eb827bb90d3605c3cf`, source fixado nesse SHA. Build preservou os checks
anteriores e passou também a incluir a regressão do autocomplete. Guard confirmou política 696,
SUPERVISED, paused=false; Next Ready. Após publicação: health HTTP 200 e endpoint anônimo
redirecionando ao login (307). Recibo atualizado em `mmv-resolution-ux-followup-audit.json`.

Na última comparação posterior, somente os checksums operacionais de agent_jobs e
qa_s28e_windows variaram em relação ao baseline; catálogo, produtos, Specs, preços, MY/FIPE,
finanças, política e arquivo permaneceram iguais. Zero decisões de homologação persistidas e
harness removido. A variação operacional não é usada como prova do fluxo MMV nem de aceite;
a origem exata dessa variação não foi atribuída às decisões revertidas e fica sem conclusão.

**Inspeção visual autenticada e comprovação operacional: PENDENTES, sem bloquear QA.**
Roteiro executável pelo operador após deploy: `MMV_RESOLUTION_UX_VISUAL_PLAN.md`.
Não há screenshots simuladas nem declaração de aceite completo. Production e Legacy intocados.

## Rollback operacional

Restaurar Web ao deployment f311189e-ba02-4d60-beeb-bfff04fd4442 e source
fix/s28-legacy-mmv-web, commit 6298a57fa4cb50aa3882b6b03de421878894840c.
Antes de iniciar, restaurar o SHA esperado no comando s28c-flight-policy-startup.mjs,
preservando todas as verificações de política 696, budgets e QA. Não remover o guard.
Aplicar `scripts/agents/mmv-resolution-ux-disable.sql` como nova migration QA para bloquear
novas decisões. Preservar tabela/eventos, vínculos, índice único e hooks de resolução/proveniência:
restaurar a função antiga integralmente faria decisões já aprovadas reaparecerem na fila.
Não há exclusão nem desfazimento automático de decisões humanas; correções exigem análise própria.
