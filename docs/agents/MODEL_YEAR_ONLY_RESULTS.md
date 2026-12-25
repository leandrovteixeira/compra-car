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
- Web focada: 119 aprovados em 9 arquivos, incluindo renderização estática dos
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
16 ignorados; os 119 testes focados desta entrega passam. Não se declara a suíte
inteira aprovada. Há falhas anteriores de navegação, layout e expectativas estáticas.

`pnpm lint` Web chega a 0 erros e 57 warnings, falhando por --max-warnings=0.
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

Commits, deployments, verificadores e auditoria pós-deploy serão registrados
no fechamento deste recibo. Production e Legacy não foram alterados.
