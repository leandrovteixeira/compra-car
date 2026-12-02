# S27 — B10 Ultra-Híbrido: configurador brasileiro como fonte de equipamentos

## Descoberta

URL oficial fornecida pelo operador: https://www.leapmotor.com.br/b10/monte.html#versao

A página apresenta seleção **B10 Elétrico** e **B10 Ultra-Híbrido**, mais seção **Itens de Série**. Fonte de marca brasileira, de prioridade superior às fichas estrangeiras para a disponibilidade no mercado BR.

## Restrição crítica de identidade

A página pública inicia com **B10 Elétrico** selecionado. A lista de itens recuperada por navegação HTML/search para a URL sem parâmetros é explicitamente **BEV**, e **não** pode ser herdada por B10 Ultra-Híbrido (REEV).

**Não usar** um dump da URL base como prova de equipamentos REEV. A seleção por interface pode ser dinâmica; o fragmento `#versao` não garante alteração de versão.

## Gate para liberar extração

1. Selecionar/obter inequivocamente **B10 Ultra-Híbrido** pelo estado do configurador (ou API/documento oficial específico do REEV).
2. Capturar a lista completa de **Itens de Série** *com* marcador da versão selecionada, URL/identificador, timestamp, hash e estado visível.
3. Extrair itens compostos em claims separados sem transformá-los em aliases automaticamente.
4. Comparar com specs ativos de QA, preservando unidade, escala, presença e ausência de evidência.
5. Cross-check com o comunicado brasileiro MY2027. Divergências entre BEV, REEV e mercados ficam em HOLD; nada em `product_specs` até revisão autorizada.
6. Reaproveitar `agent_runs`, `agent_findings`, evidências e controles de orçamento; sem novo esquema nem agente.

## Resultado da inspeção desta etapa

- Fonte brasileira prioritária: **localizada**.
- Disponibilidade do configurador para duas versões: **verificada**.
- Itens da versão REEV isolados da lista BEV: **não verificados**.
- Importação canônica: **não realizada**.

A matriz `S27_B10_REEV_MY2027_320_ACTIVE_SPEC_COVERAGE_MATRIX.csv` continua conservadora: não promove itens da lista padrão BEV à categoria de evidência brasileira REEV. O configurador é o próximo conector de fonte a validar, sem consumir tokens OpenAI até superar o gate de versão.
