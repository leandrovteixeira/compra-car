# Backlog — manutenção do catálogo canônico de Specs (após Sprint 31)

**Status:** especificação de backlog; fora do escopo de Sprint 27 e 28.

## Resultado esperado
Permitir que operador autorizado gerencie o catálogo canônico de specs, sem depender da equipe de desenvolvimento, com segurança, rastreabilidade e reversibilidade.

## Recursos mínimos
- Pesquisar, filtrar e visualizar os specs existentes por código, nome, categoria, família, tipo e unidade.
- Criar spec genuinamente novo com campos completos: código, nomes/descrições PT+EN, categoria, grupo, ordem, tipo (numeric/binary/scale), unidade, valor relativo/atributos de apresentação, notas, preços/metadados quando previstos.
- Editar rótulos, descrições, classificação e ordem com histórico de versões e proteção de integridade referencial.
- Revisar aliases globais, seus alvos e conflitos; visualizar a lista de findings que ensejaram cada aprendizado; revogar aliases inseguros sem apagar auditoria.
- Distinguir **criar novo conceito** de **associar valor ao conceito existente** e de **ensinar vocabulário global**.
- Detectar duplicidade semântica antes de criar novos atributos; bloquear códigos repetidos e mudanças incompatíveis de tipo/unidade.
- Contratos de permissão separados: Admin/Master com ações de alto impacto, confirmação explícita em alterações destrutivas.
- QA e produção segregados; promover alterações somente após regressão, com planos de rollback.
- Instrumentar impacto (quantos produtos, valores e aliases são afetados).

## Não fazer
- Não criar automaticamente um spec a partir de um finding ambiguamente classificado `SPEC_NEW`.
- Não permitir que "aprender globalmente" ensine um alias contraditório (ex.: autonomia elétrica vs autonomia total REEV).
- Não misturar criação de atributos com a implementação do adaptador de fontes Leapmotor.
- Não alterar tabelas canônicas com base apenas no texto extraído de configuradores ou PDF.

## Critérios de aceite
1. Operador cria e edita um spec em QA, revisa validações e vê o resultado em busca/comparação.
2. Código e tipos são consistentes; registros e joins existentes continuam intactos.
3. Criação a partir de finding preenche rascunho sem aprovar automaticamente.
4. Testes automáticos de autorização, idempotência, alias global, regresso de specs e snapshot de auditoria.
5. Produção não recebe alterações sem decisão de publicação.

**Fase candidata:** Sprint 32+ (após Sprint 28 Arquitetura, 29 Competitive Intelligence, 30 Multi-Source e 31 Media Enrichment).
