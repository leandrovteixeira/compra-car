# 28D — conflitos de fonte na projeção existente de Revisões

13/12/2026. Branch `fix/s28d-source-conflict-review`, base exata Web QA97f7c80a.

O handoff Ford produziu três ambiguidades reais. A deduplicação de observações
genéricas sem versão ocultava os conflitos Transit Furgão e Minibus quando
encontrava um NEW_MODEL histórico com versões. Uma proposta anterior não resolve
um conflito novo entre conteúdo visível e JSON oficial.

O ajuste mantém os códigos existentes AMBIGUOUS_IDENTITY/MMV_AMBIGUOUS. Somente
os diagnósticos VISIBLE_AND_STRUCTURED_MODEL_CONFLICT e VARIANT_LABEL_CONFLICT
evitam a supressão; a chave de negócio inclui diagnóstico e URL. A recomendação
solicita confronto da evidência. Não cria proposta aplicável, aprovação, página,
agente, fila ou mudança financeira. Os findings permanecem imutáveis.

Projeção pura dos recibos QA reais confirmou os três IDs visíveis:

- `0834a379-864c-4662-aefe-d6e6f8c88334`: Ranger XLS, descritor diferente.
- `08a56567-380d-406d-966d-142470bf3292`: Transit Furgão versus E-Transit.
- `1d0242e5-a0ea-4dbd-bf90-9e6a891f2dba`: Minibus versus rótulos Vidrada.

Teste novo passou, incluindo preservação da supressão de duplicata genérica.
Regressão dos dois arquivos:20 passaram,3 falharam. As mesmas três falhas foram
reproduzidas nos arquivos exatos do commit97f7c80a: preferência por snapshot antigo,
modelo Tasman sem versão e encaminhamento de MY para MMV. Não foram alteradas
por esta correção. Typecheck dos9 pacotes e build passaram.

Gates globais executados: lint falha em dívida anterior; test interrompe no core
com6 falhas/1116 passes; format:check aponta248 arquivos. Não são gates verdes.
Gates focados da implantação preservam a regressão homologada da Web QA.
Primeira imagem14c2d9ab não iniciou: artefato.next ausente; logs mostraram que
o comando remoto encerrou após o filtro com aspas, sem executar os comandos
seguintes. Teste isolado em arquivo próprio, sem filtro; nova imagem exige
toda a cadeia original de testes/build e BUILD_ID não vazio.
Nenhuma validação visual por navegador é afirmada; foi validada a projeção real
e o build. Deployment QA4610f2b4-9899-4fc0-b5ed-21c3a8bda81d SUCCESS,
código6c0bc79b.80 testes remotos passaram, build/BUILD_ID e saúdeHTTP200.
Inicialização confirmou revisão184 DISABLED/pausada; nenhum job novo.

Política fechada antes da publicação: revisão184 DISABLED/pausada/FordOFF/GateOFF,
zero jobs abertos. O relatório operacional completo está na branch do Worker:
`docs/agents/S28D_BRAND_MMV_CANONICAL_HANDOFF.md`.
