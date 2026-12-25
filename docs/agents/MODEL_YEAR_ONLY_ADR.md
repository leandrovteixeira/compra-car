# QA: MODEL YEAR como único ano funcional

Data: 25/12/2026. Decisão de produto definitiva; aplicação somente em QA.

## Contrato

A identidade administrativa e de importação é marca, modelo, versão e MY,
com a normalização textual já existente. Formulários, DTOs, comparação,
PDF, catálogo, resolução comercial e agentes deixam de exigir, transmitir,
preencher ou apresentar ano de produção. O seletor MY é independente.

Os adapters incluem os produtos com metadados históricos nulos na consulta
normal, sem uma segunda consulta compensatória. O status de preenchimento
de Specs continua disponível por um método do adapter.

## Compatibilidade e dados históricos

`production_year` permanece nullable. Nenhuma coluna, linha histórica, ID,
Spec, preço, revisão humana ou política foi removida ou preenchida.
O DTO bruto permite a coluna opcional apenas por compatibilidade de armazenamento.
Templates antigos podem conter uma coluna obsoleta, ignorada na importação.
O validador comercial valida uma projeção sem esse metadado e não modifica
o artefato de origem. JSON técnico de revisões oculta os campos obsoletos;
evidências oficiais originais não são reescritas.

As três assinaturas históricas de RPC de duplicação continuam aceitando
o argumento legado, agora sem utilizá-lo. Inserts operacionais omitem a coluna.
Um guard de banco mantém o valor histórico em UPDATE e deixa NULL em INSERT,
inclusive para clientes antigos. A migration não atualiza os 19 produtos com PY NULL.

## Duplicidades e concorrência

Foram encontrados 50 grupos históricos com a mesma marca/modelo/versão/MY.
Não há fusão nem troca de identidades canônicas. Uma edição com identidade
inalterada permanece permitida; uma nova identidade ou alteração que conflite
recebe SQLSTATE 23505. O banco usa índice de busca por identidade e advisory
lock transacional por identidade no isolamento READ COMMITTED usado pelo serviço.
Não se afirma uma prova concorrente em outros níveis de isolamento.

A associação MMV/MY possui índice único. Resolução documental ambígua entre
produtos históricos continua bloqueada por identidade, sem solicitar ano de
produção para escolher arbitrariamente um produto. O catálogo preserva IDs
empatados no mesmo MY; não utiliza metadado histórico como desempate.

## Orquestração e limites

Foram substituídas 18 funções existentes: seleção/aplicação MY, duplicação,
importação de Specs, FIPE, evidências e continuidade Spec/Price. A identidade
usa MY. A descoberta forward-only FIPE, fontes oficiais, decisões humanas,
guards de revisão, fingerprint, idempotência, concorrência e orçamento permanecem.
Não foram executadas inferências pagas nem criados jobs de demonstração.

Web e Worker partem de seus próprios heads de QA. Não se publica a árvore
antiga do Worker sobre a Web. Production e Legacy permanecem intocados.

## Auditoria de referências

Referências operacionais restantes têm propósito explícito: DTO bruto opcional,
compatibilidade de leitura de templates/artefatos antigos, filtro de apresentação,
guards de preservação, argumentos de RPC ignorados e testes de regressão.
Migrations históricas, exportações Appsmith arquivadas e evidências históricas
permanecem como registro; não são novos leitores/escritores operacionais.
Fixtures SQL e consultas atuais de inspeção passam a usar MY.

## Verificação

Ver [recibo operacional](MODEL_YEAR_ONLY_RESULTS.md). Testes SQL em QA usam
cópias temporárias das funções/tabelas reais e ROLLBACK, sem alterar os 19
produtos. Isso não equivale a uma operação visual autenticada no navegador.
