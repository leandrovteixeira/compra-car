# VINCULAR MMV: identidade comercial em QA

28/12/2026. Escopo exclusivo do autocomplete de VINCULAR MMV na revisão.

As sugestões agrupam Marca + Modelo + Versão, normalizando caixa, espaços e
Unicode NFKC. MY não participa da chave nem do rótulo. Não há agrupamento fuzzy:
EV48 e EV58 continuam distintos. O representante prioriza compatibilidade,
depois MMV canônico, depois identificador estável. Produtos sem mmv_id continuam
selecionáveis com seu handle e selectionToken originais.

O comando mantém o contexto e o MY do produto revisado. O backend existente
continua responsável por canonicalização, dedupe, locks, idempotência e rejeição
de tokens obsoletos. Nenhum contrato, migration ou seletor genérico foi alterado.

## Evidência

- 23 testes focados aprovados, incluindo 8 novos casos de agrupamento.
- Typecheck e build completos aprovados.
- Prova SQL em QA: `scripts/agents/test/mmv-commercial-autocomplete-proof.sql`.
  PASS dentro de BEGIN/ROLLBACK: selecionar produto 1087 (MY2026) para revisar
  1123 (MY2027) cria uma identidade comercial, associa ambos ao mesmo MMV,
  preserva todos os demais campos, mantém MY2027, confirma replay idempotente
  e rejeita token obsoleto. Nenhuma decisão de operador foi persistida.
  Leitura posterior confirmou ambos mmv_id NULL e MY2026/MY2027 preservados.
- Lint geral: 55 warnings preexistentes, zero erros. Format geral: 221 arquivos
  fora do padrão. Test geral: 10 falhas e 1123 sucessos no core, sem alterações
  nesse pacote. Inclui limites temporais na execução concorrente; não implica
  aprovação da suíte geral.

PENDENTE: conferência visual autenticada (host de navegador indisponível nesta
sessão). A prova transacional não substitui a decisão humana real.

Publicação limitada ao Web QA. Worker, Flight 696, Production e Legacy preservados.
Commit publicado: `c9336d87a086b4ec286b365f024be4dbe434fb84`.
Deployment `c2b5df20-223b-4ff4-9f19-a0b2b983f56e`: SUCCESS em
28/12/2026 21:49 BRT. Saúde HTTP 200 e rota MMV protegida com HTTP 307 para
login. Startup confirmou `QA_FLIGHT_START revision=696 mode=SUPERVISED paused=false`.
ESLint e Prettier dos três arquivos TypeScript alterados aprovados; git diff
sem erros de whitespace, nenhum arquivo Legacy modificado. Worktree limpo após
os commits; alterações anteriores da raiz foram preservadas.

Rollback: restaurar o SHA do verificador de startup para
`e8e65098717ebae04d00876072cbf9b6e3a97672` e redeploy desse mesmo commit no Web QA.
