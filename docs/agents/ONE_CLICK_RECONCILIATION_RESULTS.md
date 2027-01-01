# Sprint 28 — reconciliação em uma confirmação (QA)

**Publicação técnica QA; aceite operacional PENDENTE.** O usuário escolheu realizar
o vínculo real de 1173 na própria sessão autenticada. Nenhuma aprovação desse caso
foi executada pelo agente. Testes com rollback não substituem essa comprovação.

## Comportamento

- Busca única em modelos, versões e todos os registros existentes, com ou sem vínculo,
  inclusive registros inativos. Aliases confirmados participam da busca.
- Os resultados exibem somente marca/modelo/versão/MY. Origem de armazenamento,
  estado canônico, IDs, dedupe e tokens permanecem no backend.
- VINCULAR aceita o registro encontrado. O backend reutiliza sua versão já confirmada
  ou cria/reutiliza a versão necessária, aplica a associação e registra proveniência.
- CRIAR repete a busca dentro da transação e reutiliza equivalência exata/alias.
  Uma corrida de criação não exige outra etapa de canonicalização do operador.
- REJEITAR registra a decisão sem editar/excluir o cadastro; a supressão por
  evidência/contexto inalterado permanece.
  Usa o contexto atual mesmo se o operador apagou os campos editáveis.
- Outros registros são associados somente com marca/modelo/versão exatos, um único
  registro naquele MY e ausência de outro vínculo nesse MY. Limite de dez por
  transação; colisões permanecem pendentes. Nenhum produto é criado ou mesclado.
- Tokens de seleção são revalidados sob lock. Modelos/versões distintos e seleção
  obsoleta são recusados; Ora 03 não pode ser associado a Ora 5.
- Autocomplete mantém debounce de 250 ms e descarte de respostas obsoletas.
- O drawer de identidade fica restrito aos campos, busca, três ações e fontes
  recolhidas sob demanda. O cadastro também perdeu a etapa de criar identidade.
- Aplicações autorizadas dos agentes continuam na mesma primitiva e nos mesmos
  controles de prova e política. Match comprovado reutiliza a versão; evidência
  suficiente permite criação; ambiguidade continua em Revisões.
- FIPE/MY/Spec/Price são reavaliados pelo Planner existente. MY não participa da
  identidade nem é inventado. Spec e Price preservam suas dependências independentes.

## Railway e CSRF

O POST comparava Origin com a URL interna do request atrás do proxy. Agora aceita
exclusivamente https://compra-carqa.up.railway.app em APP_ENV=qa, rejeita Origin
ausente/diferente e Sec-Fetch-Site cross-site. Host e X-Forwarded-Host não definem
origens confiáveis. Permissão agents/write e ator da sessão continuam obrigatórios.
O endpoint permanece indisponível em Production. Os testes usam URL interna Railway
com origem pública válida e tentativas de spoofing dos headers.

## Verificações executadas

| Verificação | Resultado |
| --- | --- |
| Web: autocomplete/decisões/CSRF/cadastro | 7 arquivos, 48 testes aprovados |
| Adapter: RPC, associação e arquivo | 3 arquivos, 10 testes aprovados |
| Core: identidade, MY, Price e arquivo | 5 arquivos, 30 testes aprovados |
| Worker publicado: domínio downstream | 7 arquivos, 28 testes aprovados |
| Worker publicado: jobs FIPE/MY/Price | 5 arquivos, 24 testes aprovados |
| SQL | PASS, rollback: link sem/com vínculo, CREATE/reuso, rejeição, aliases, MYs compartilhados, proteção de versão/modelo, stale token, Specs/preços/arquivo/finanças e match automático comprovado |
| Concorrência HTTPS | PASS: duas sessões sobrepostas, aplicação serializada, ambas revertidas; probe removido |
| pnpm typecheck | 9 tarefas aprovadas |
| pnpm build | Aprovado, execução final one-click-final-build.log |
| Lint focal | Aprovado |
| pnpm lint | Executado; 55 warnings existentes, zero errors; limite de warnings torna o check vermelho |
| pnpm test | Executado; 1124 aprovados, 9 falhas: seis falhas conhecidas e três timeouts de Domain Mapping |
| pnpm format:check | Executado; 222 arquivos com divergência geral; arquivos alterados formatados |

Node local 24.18 diverge do engines 22.x. Não foram corrigidos arquivos fora do
escopo para transformar os checks gerais em verdes. Checks anteriores do Railway
são preservados. Recibos SQL, concorrência, preflight e busca real acompanham este relatório.

## Caso 1173 e comprovação pendente

A consulta real por Ora encontrou Ora 5 BEV58 MY2027, selecionável sem vínculo
prévio, e registros Ora 03 separados. O teste transacional desse vínculo preservou
o ID 1173, as 151 Specs, MY2027 e preços; foi revertido.

O registro persistido continua sem vínculo, conforme escolha do usuário. O aceite
depende de executar a decisão real em sua sessão e observar o próximo poll natural.
Não se declara concluída a homologação com dados de teste ou pela simples existência
de uma função/recibo de replanejamento.

## Roteiro para sua sessão autenticada

1. Em https://compra-carqa.up.railway.app, abrir a revisão de Ora 5 BEV58 MY2027.
   Conferir marca/modelo/versão e 151 Specs no cadastro 1173.
2. Digitar Ora na busca e selecionar **GWM Ora 5 BEV58 MY2027**.
   Conferir que Ora 03 é um registro distinto.
3. Clicar **VINCULAR uma única vez**. Não há etapa de canonicalização ou justificativa
   adicional. Confirmar sucesso sem erro de origem.
4. Reabrir 1173: conferir mesmo ID, MY2027, 151 Specs e preços preservados.
   A revisão deve estar resolvida; nova busca deve reutilizar a versão existente.
5. Acompanhar o próximo poll natural: registrar a reavaliação FIPE/MY/Spec/Price e
   seus resultados ou bloqueios reais de fonte/Gate/orçamento. Não disparar job pago.
6. Em outros casos apropriados, testar CRIAR com equivalente existente, nova versão
   e REJEITAR. Conferir que não surgem duplicações nem alterações no caso rejeitado.
7. Conferir teclado e viewport móvel; fontes ficam recolhidas. Registrar horário,
   resultado e capturas reais. A inspeção visual autenticada permanece PENDENTE.

## Operação protegida e reversão

Migrações QA: 20261228012311 (fluxo), 20261228012333/356 (probe removido),
20261228012620 (aliases), 20261228013329 (rejeição independente dos campos).
Política 696, cinco marcas ON, Ford OFF, quatro janelas/dia,
Gate, budgets, UNKNOWN e concorrência global preservados. Arquivo checksum
134d32179e1ed3a1d66cf4f8105cf87e preservado. Production e Legacy intocados.

Worker permanece no SHA 87701bb0; não requer nova publicação. A reversão do Web
pode repinar eb24f3e3. Para restaurar a busca antiga, uma migração não destrutiva
deve fazer qa_mmv_resolution_search retornar qa_canonical_identity_search novamente.
Não remover registros, vínculos, proveniência, arquivo nem índices/tabelas do catálogo.

## Publicação final

Web bc76410f / deployment ce0d5c5f: SUCCESS, health 200, rotas administrativas
sem sessão redirecionam ao login (307). Startup confirma revision=696 SUPERVISED.
Worker mantido. O drawer móvel não fecha ao usar campos, teclado ou opções do
autocomplete em portal; os rótulos técnicos foram removidos também da lista.
Uma publicação intermediária e14f foi recusada pelo guard de SHA durante a troca;
a versão final passou o guard. Nenhum bypass foi adicionado.

Auditoria final: todos os checksums do snapshot protegido iguais ao preflight,
arquivo intacto e 1173 ainda sem vínculo, MY2027, 151 Specs, revisão ativa.
Recibo: one-click-deployment.json. A transação real e sua retomada do Planner
continuam PENDENTES para a sessão do usuário; inspeção visual não foi simulada.
