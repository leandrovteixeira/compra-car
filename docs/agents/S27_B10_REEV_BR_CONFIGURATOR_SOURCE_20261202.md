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


## Diagnóstico confirmado — dinâmica do configurador

A extração estática de `/b10/monte.html#versao` devolve os **Itens de Série do B10 Elétrico (BEV)**, que é a seleção padrão. A existência de um bloco `Itens de Série` no HTML não implica que seus itens pertençam ao REEV. O `#versao` é âncora de navegação, não parâmetro de identificação de motorização.

A causa principal não é uma falha de LLM: o coletor usado neste piloto só recebeu HTML estático de artigo, **não executou a interface do configurador**. Não corrigir isso com prompts ou inferir equipamentos do BEV.

### Implementação mínima necessária — fonte dinâmica

1. Reutilizar o conector de aquisição/browser existente, se houver; caso não haja, criar **um adaptador de aquisição de páginas dinâmicas**, sem novo agente, tabela ou sistema.
2. Abrir configurador oficial BR; selecionar explicitamente o cartão **B10 Ultra-Híbrido** via controle da página. Aguardar a atualização dos dados, sem depender de sleep arbitrário.
3. **Gate fail-closed:** verificar simultaneamente indicador/heading da versão selecionada e identificação REEV/Ultra-Híbrido no resumo ou dados estruturados da mesma seleção, com atributo da fonte. Se apenas `B10 Elétrico` estiver disponível, abortar com código `SOURCE_VARIANT_NOT_VERIFIED`.
4. Extrair somente o bloco de **Itens de Série** associado à versão comprovadamente selecionada; preservar texto, ordem, preço/versionamento se disponível, URL efetiva, data, evidência da seleção e hash. O selector DOM deve ser descoberto em sessão real do navegador, não inventado.
5. Separar itens compostos (ex. ESP + TCS, mirror + blind spot) em claims canônicos, mantendo relação com frase original. Ausência da lista nunca é negação de equipamento.
6. Alimentar `classifySupervisedSpecClaims27`, `agent_findings` e telemetria atuais em modo `reviewOnly`, sem gravação em `product_specs`. Confirmar nenhuma contaminação do BEV.
7. Registrar contagem de itens de série **capturados vs. observações de equipamento**. A cobertura `32/40` do comunicado **não representa cobertura de veículo**, e não deve aparecer como tal.

### Estratégia multifontes para campos técnicos

- **Autoridade A — oficial BR para versão REEV:** configurador selecionado, comunicado Stellantis, manual/ficha BR. Dados conflitantes entre páginas oficiais: `HOLD` com evidência de ambos.
- **Autoridade B — imprensa brasileira identificando Ultra-Híbrido:** confirma ou complementa atributos técnicos e equipamentos, mantendo o `source_type=PRESS`, data, segmento/citação e `reviewOnly` até validação da identidade.
- **Autoridade C — fábrica em outro mercado:** apenas descoberta de candidatos; nunca transpor automaticamente presença, configurações ou medidas ao Brasil.
- **Nunca:** importar itens da seleção BEV como REEV por semelhança, nem converter WP/cv/Nm/m² sem política de unidade e metodologia.

Fontes localizadas nesta investigação:

- OEM BR (tecnologia e 218 cv / 240 Nm / 18,8 kWh): https://www.media.stellantis.com/br-pt/leapmotor/press/leapmotor-b10-ultra-hibrido-2027-amplia-a-unica-gama-com-tecnologia-reev-do-brasil
- OEM BR (itens ADAS e lançamento): https://www.media.stellantis.com/br-pt/leapmotor/press/leapmotor-b10-ultra-hibrido-chega-as-concessionarias-de-todo-o-brasil-por-r-179-990
- Webmotors BR (bancos dianteiros elétricos/ventilados, tampa elétrica, 12 alto-falantes): https://www.webmotors.com.br/wm1/carros/lancamentos/impressoes-b10-ultra-hibrido?view_app=true
- R7 BR (suspensão recalibrada e espelhamento sem fio): https://noticias.r7.com/prisma/autos-carros/teste-com-leapmotor-b10-correcao-de-rota-a-brasileira-24102026/

**Estado:** fontes identificadas e requisitos definidos; aquisição dinâmica do configurador ainda não implementada/validada. Nenhuma afirmação de cobertura integral ou importação canônica.
