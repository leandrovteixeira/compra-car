# Operador automotivo — modo padrão do Research Runner

**Decisão de produto (2026-12-02):** IA emula um operador do cadastro, não um extrator de uma única página. Ordem de investigação padrão e verificações abaixo. Implementação total do loop incremental ainda pendente.

## Rotina de 5 etapas

1. **Radar de lançamentos BR / Watcher** — vasculhar notícias brasileiras e comunicados; registrar marca/modelo/versão, motorização, estágio (RUMOR, EXPECTED, ANNOUNCED, AVAILABLE), janela provável de chegada, fonte e grau de certeza. Cruzar com produtos/launch map para evitar duplicados. Não transformar previsão em disponibilidade.
2. **Descoberta de fontes / Brand** — procurar fabricante e distribuidor oficial BR, todas as famílias e versões, configuradores dinâmicos, fichas técnicas HTML, PDFs/catálogos, listas de equipamento, preços, releases; indexar também fontes confiáveis de imprensa e **documentos enviados pelo operador**, vinculando marca/modelo/versão/MY e classificação de leitura (DESCOVERED, HTTP_VERIFIED, CONTENT_VERIFIED, VARIANT_VERIFIED). Fontes oficiais + documentos do usuário primeiro, imprensa para lacunas.
3. **Ano-modelo e FIPE / FIPE+MY** — usar catálogo de MMVs atuais, checar FIPE por identidade exata, código, descrição e MY, contrastando com site oficial. Reportar divergências. Nunca deixar a nomenclatura FIPE determinar automaticamente a versão comercial.
4. **Preços atuais / Price** — comparar MSRP BR corrente por modelo/versão/MY com último valor confirmado. Isolar ofertas, preço de lançamento, preço de concessionária e preço FIPE; guardar data e validade.
5. **Especificações / Spec** — novo MMV ou specs insuficientes: começar pelo catálogo/documentos fornecidos, PDF oficial, tabela de versões e configurador devidamente selecionado; completar com press releases e imprensa com escopo confiável. Confrontar com os 320 specs ativos e aliases aprovados. Reutilizar specs confirmados da mesma geração/MMV de MY anterior quando não houver evidência de alteração (carry-over), preservando origem e período. Não confundir silêncio com ausência de equipamento.

## Comportamento obrigatório

- **Loop em vez de passagem única**: localizar → ler → conciliar → listar lacunas → investigar fontes alternativas → concluir somente com resultados e pendências justificadas.
- **Dois ritmos:** ronda incremental frequente (radar e preços e fontes alteradas), aprofundamento apenas para MMV novo, facelift, mudança de geração, MY não conciliado, specs insuficientes ou documento novo. A cadência de seis horas ainda NÃO está ativa.
- **Cada execução conhece o inventário existente**: catálogo canônico, fontes já analisadas, hash/documentos Drive, último checkpoint importado, pendências anteriores. Findings anteriores não são fontes de verdade; decisões aprovadas são.
- **Documentos enviados pelo usuário** são fontes prioritárias; sem conector Drive no runtime não afirmar que foram lidos. Extrair tabelas preservando páginas e layout; bloquear células marcadas VALIDA(R), unidades e variantes ambíguas.
- **Status explícitos:** NOT_STARTED, SOURCE_MISSING, SOURCE_UNREADABLE, SOURCE_FOUND, EVIDENCE_GATHERED, REVIEW_REQUIRED e CONFLICT. 50 findings/25 URLs no piloto são limites de tamanho, jamais metas de cobertura ou sinal de conclusão; excedente deve pedir paginação ou estágio adicional, não ser descartado.
- **Nenhuma escrita canônica automática**, orçamento e telemetria controlados por ciclo; saída TXT/JSON versionado para importação QA, com fontes e evidências auditáveis.

## Verificações de aceite

- B10 REEV 2027: fontes existentes e catálogo enviado primeiro, carry-over condicionado a ausência de mudança, no mínimo evidência de 60–70 atributos (meta, nunca completar com suposições) e transparência quanto a lacunas. O catálogo enviado gerou 77 candidatos, dos quais 61 inicialmente diretamente mapeáveis e 16 exigem revisão semântica; ainda não significa 77 aprovados.
- Descoberta nacional: identificar um novo lançamento BR ainda fora do cadastro, sem solicitarmos a URL inicial.
- FIPE/MY: detectar um MY novo e um conflito de denominação sem sobrescrever o cadastro.
- Price: detectar uma alteração real de MSRP sem tratar FIPE/promoção como MSRP.
- Documentos: novo PDF na pasta de referência altera somente o modelo/versão compatível; segundo ciclo sem mudança não duplica findings.

**Estado atual do código:** somente a política de investigação do **escopo de um veículo** foi aplicada nas instructions do `scripts/agents/research-batch-runner.ts`. O orquestrador nacional, downloads automáticos do Drive, paginação de 70+ specs, checkpoint confirmado, importador QA e agendamento em 6h NÃO foram implementados. Não relatar esse modo como operacional antes dos testes de ponta a ponta.
