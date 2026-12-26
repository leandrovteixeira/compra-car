# QA: recibo operacional MY-only

## Escopo e migration

Somente QA: Supabase `shfsjyjxmgwnlexmdkcs`; Railway projeto
`ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. O nome interno do ambiente Railway
é `production`, dentro do projeto Compra Car QA; não é o projeto Production.

Migration aplicada: `20261225231109_qa_model_year_only_catalog`.
Nenhum UPDATE de produtos existentes, backfill, DROP COLUMN ou mudança de política.

Baseline: 25/12/2026 20:10:59 BRT, 376 produtos, 30 associações MMV/MY.
19 produtos com PY NULL: 1236, 1237, 1238, 1239, 1240, 1241, 1279, 1280,
1281, 1282, 1283, 1284, 1285, 1286, 1287, 1288, 1289, 1296, 1297.
Após migration: as 19 linhas completas e todos os 376 pares ID/PY são idênticos.
Todas as associações MMV/MY, revisões, reservas e política também são idênticas.

Hashes MD5 para comparação de conteúdo completo, ordenado por ID:

| Conjunto | Antes e após migration |
| --- | --- |
| product_specs | 1096d7a3526352bf0c4f69d97769b195 |
| product_public_prices | a04ddf43df23088c065498836de32506 |
| agent_reviews | 2347f287e7e46575f00582d6626d2ff3 |

Política 696, cinco marcas ON (BAIC, GWM, Jeep, Kia, Volkswagen), Ford OFF,
globais inalterados, seis agendas 4x/dia, Gate e limites preservados.
65 reservas preservadas integralmente, incluindo UNKNOWN. Sem execução paga nesta entrega.

## Testes executados

- Domínio focado: 176 testes aprovados em 7 arquivos; mais regressões MY-only
  BAIC T1 PRO/MAX MY2027, NULL/histórico preenchido e identidade inalterada.
- Web focada: 121 aprovados em 9 arquivos, incluindo renderização estática dos
  formulários criar/editar/duplicar, conversões, resolução, PDF e serviço de catálogo.
- Adapter Supabase: 143 aprovados, 3 ignorados em 24 arquivos.
- Worker: 47 aprovados em 10 arquivos (MY, reuso, handoff, FIPE e orçamento).
- Typecheck global: aprovado nas duas árvores.
- Build global: aprovado nas duas árvores; warnings anteriores de imagens/Next.
- SQL QA MY-only: 10 casos aprovados em cópias temporárias das funções e tabelas
  reais: criação PRO/MAX sem PY, publicação/despublicação, edição, duplicação por MY,
  conflito apesar de PY diferente, preservação de PY e NULL históricos, Specs/preços íntegros.
- SQL QA FIPE forward-only: `28L PASS`, sem produto retroativo, com reexecução idempotente.
- Auditoria pg_proc: nenhum leitor/escritor operacional restante de PY fora dos
  guards históricos e das assinaturas de RPC ignoradas.
- Nenhuma Spec de ano de produção encontrada no catálogo QA.

Os testes SQL são regressões isoladas no PostgreSQL de QA; não são cliques
reais do operador nem criação de produtos canônicos de demonstração.

## Checks globais e limitações

Os cinco comandos obrigatórios foram executados. `pnpm test` global não está
verde: core Web com concorrência limitada registra 1117 aprovados e 6 falhas,
as mesmas seis reproduzidas no head base cd897737. Core Worker registra 1620
aprovados e 10 falhas. As mesmas 10 falhas foram reproduzidas em snapshot somente leitura do head base d7be0152 (1619 aprovados); nenhuma falha adicional de domínio com concorrência limitada.
A execução global sem limitar workers também registrou timeouts de testes maiores.

Web completa antes dos últimos ajustes de fixtures: 775 aprovados, 64 falhas,
16 ignorados; os 121 testes focados desta entrega passam. Não se declara a suíte
inteira aprovada. Há falhas anteriores de navegação, layout e expectativas estáticas.

`pnpm lint` Web chega a 0 erros e 55 warnings, falhando por --max-warnings=0.
Worker para em 7 erros em arquivos anteriores fora da alteração funcional.
`pnpm format:check` encontra dívida anterior em 229 arquivos na Web e 409 no Worker; os arquivos
TS/TSX/JSON alterados foram formatados. Não foi aplicada formatação global ao repositório.
O host local usa Node 24.18.0, enquanto o projeto declara Node 22.x.

Validação visual autenticada PENDENTE: o helper Computer Use não inicia
(`os error 3`). Renderização estática e inspeção de código não são evidência visual
de QA. Cadastro de Modelos, edição Arcfox T1, duplicação e novo veículo ainda
precisam da conferência visual autenticada; nenhuma captura foi fabricada.

## Template e guias de importação

Template XLSX atualizado: somente MY, sem coluna de fabricação. 49 testes de
parser/compatibilidade aprovados. Headers e renderização foram inspecionados;
dropdowns passaram de J/M para I/L com a remoção da coluna. Somente o XML da
aba Products e as configurações de cálculo do workbook mudaram; as demais
partes ZIP são byte a byte iguais. Checks de fórmulas e ordem XML aprovados.
O render é do template local e não substitui a validação visual autenticada de QA.
Guias e prompt de importação vigentes foram alinhados ao contrato MY-only.

## Publicação

### Commits e deployments

| Serviço | Commits de implementação | Commit publicado | Deployment QA |
| --- | --- | --- | --- |
| Web | 959edfc7, 71b93631, 28b8e2a8 | 28b8e2a8f9d2ed023003da0733e8557a83460ab4 | 2fea77ba-96bf-437c-9c1f-fb63ed37a245 SUCCESS |
| Worker | 49eaa948, 5fdc82a3, bd7f1e67 | bd7f1e671058c24ea255914bd86ee0970ad72f4d | 96aa5cf6-6abb-402a-8c02-83f510b48f45 SUCCESS |

As fontes estão fixadas nesses commits. O fechamento documental posterior não
dispara outro deploy. ADR, AI_CONTEXT e CHANGELOG foram atualizados nas duas árvores.
Estado final de Git limpo nas árvores da entrega; as 51 entradas preexistentes
da raiz foram preservadas. Nenhuma alteração em Legacy ou no projeto Production.
Scan das linhas adicionadas: zero correspondências com padrões de credenciais.

O primeiro build do Worker (0a615875-1231-4095-9987-57338ee50943) falhou porque
o teste de diagnóstico assumia NODE_ENV=test. O teste agora habilita explicitamente
o diagnóstico seguro; 43 testes de adapter passaram com NODE_ENV=production.
O build final do Worker passou em todos os conjuntos focados e quatro typechecks.
O build final da Web passou nos testes focados, no build Next e na checagem de tipos.

### Provas no ambiente publicado

- Web: verificador 9f4d5de7-2ca2-4347-8b2a-9a2aa37fcb1f VERIFIED:
  GET https://compra-carqa.up.railway.app/api/health → 200 em 261 ms.
- Autenticação: verificador browser 16fd72f8-f2d2-4491-9958-476bdb1dd1fe VERIFIED:
  /admin/products/new exige login; encontrou input[type=email] e texto Entrar.
  Isso prova a proteção, não o formulário autenticado.
- O verificador inicial do formulário (8d378285-d532-45d6-95d5-eba97b0fac54)
  FAILED porque o seletor MY não estava na página anônima; o HTTP registrou 307
  para /admin/products/new. Não houve bypass de autenticação.
- Worker real iniciou em 25/12/2026 21:00:58 BRT, recovery IDLE; polls posteriores
  retornaram claimedJobs=0, com duração aproximada de 6,7–7,4 segundos.
- **PENDENTE operacional:** verificador a6c1edff-4d20-4f8a-8388-fb202ba294fd FAILED:
  um AGENT_JOB_CLAIM_FAILED, SQLSTATE 57014, stage=PAID_PREFLIGHT,
  durationMs=8180 em 25/12/2026 21:02:17 BRT. Os polls seguintes voltaram a retornar
  sem erro. Às 21:03:03 BRT havia zero jobs QUEUED e zero em execução.
  Não se declara recuperação integral nem ausência de erros do Worker.
- A etapa identificada chama qa_s28_paid_plan: percorre conflitos por marca e
  preflights por agente/marca. Não foi provada a consulta interna responsável,
  nem atribuída causalidade ao hotfix sem comparação de desempenho.
  Não foi invocado manualmente o caminho pago para investigar o timeout.
- A primeira verificação do Worker não chegou ao runtime por falha de build;
  a verificação posterior falhou no runtime. Foi respeitada a orientação do
  verificador de interromper novos redeploys após falha repetida da mesma alegação.
  O timeout exige continuação específica; não foi mascarado ou contornado com
  aumento de limite, Gate, nova política, inferência paga ou execução manual de jobs.

### Auditoria final dos dados

Repetida em 25/12/2026 21:02:30 BRT, após os deployments: os 19 registros completos
com PY NULL, todos os 376 pares ID/PY, as 30 associações MMV/MY e os hashes de
Specs, preços e revisões continuam iguais ao baseline. As 65 reservas completas
(16 UNKNOWN), o Gate e toda a política 696 continuam iguais. Zero custo de
inferência iniciado por esta entrega; o preflight registrou providerAttempts=0.

**Aceite ainda parcial:** faltam a validação visual autenticada das quatro telas
solicitadas e a resolução/prova do timeout PAID_PREFLIGHT. Código e migration
MY-only publicados em QA; nenhuma aprovação ou configuração do operador foi alterada.

