# Sprint 27 — Preparação da revisão canônica em QA

Base de trabalho `839c6d1`, PR #33. A preparação usa consultas SELECT em QA e mantém a habilitação da revisão canônica desligada por padrão. O SQL permanece como rascunho.

## FIPE e identidade

Em QA, `fipe_vehicle_models`, `fipe_reference_values` e `fipe_reference_months` tinham zero linhas. O baseline legado exclui dados de negócio. Houve oito execuções FIPE concluídas (GWM, Leapmotor e Ford), nove candidatos de mapeamento, quatro mapeamentos e 62 valores no histórico canônico, com referências entre outubro e dezembro de 2026. O worker escreve candidatos e histórico nas tabelas do agente. Nenhum escritor para a antiga tabela de modelos foi identificado no caminho executado. O worker parte da fila de MMVs sem mapeamento e retorna zero quando ela está vazia. A Jeep não teve execução FIPE observada e QA não tinha MMV canônico para Compass. Uma falha genérica de job Ford em novembro não explica o vazio da tabela legada.

| Compass MY2027 | MVS | FIPE candidata | Identidade e tratamento legado |
| --- | --- | --- | --- |
| Sport Flex | 675CA21 | 017072-0 | Par ativo/inativo MY2026 sem MMV. Resolver a identidade e validar MY2027 separadamente. |
| Longitude Flex | 675CD21 | 017071-2 | Par ativo/inativo MY2026 sem MMV. Manter identidade distinta das MHEV. |
| Blackhawk Hurricane Flex | 6751LZ1 | 017106-9 | Par ativo/inativo MY2026 sem MMV. Confirmar propulsão e tração além do nome. |
| Longitude Night Eagle MHEV | 675CD01 | 017116-6 | Sem par legado equivalente identificado. Tratar como candidato distinto de Longitude Flex. |
| Série S MHEV | 675CJ01 | 017115-8 | Par ativo/inativo legado MY2026 1.3 TGDI. A propulsão MHEV exige validação própria. |

Todos os códigos são candidatos para **MY2027, dezembro de 2026**. A publicação da Jeep confirma a oferta e o MHEV, e a página Webmotors também exibia os códigos das três versões Flex. A aprovação depende de conferência oficial por código e pelo ano-modelo retornado. [fipeX MY2027](https://www.fipex.com.br/preco/jeep/compass/2027) · [Webmotors MY2027](https://www.webmotors.com.br/tabela-fipe/carros/jeep/compass/2027) · [Stellantis](https://www.media.stellantis.com/br-pt/jeep/press/jeep-compass-2027-estreia-motorizacao-mhev-de-48v-amplia-eficiencia-e-reforca-tecnologia-seguranca-e-vocacao-4x4) · [Consulta oficial FIPE](https://fipe.org.br/pt-br/indices/veiculos)

Usar o fluxo existente de revisão MMV com a marca Jeep BR ativa. Por MVS, pesquisar identidade e aliases, confrontar propulsão e ano, registrar ambos os IDs legados e encaminhar os pares para decisão de duplicidade. O estado ativo é um indício operacional. A identidade de um par continua pendente até o operador verificar os dois registros e suas referências. Reusar apenas identidade única confirmada. Quando não houver essa identidade, encaminhar candidato de cadastro ou atualização no fluxo MMV. Validar o código FIPE no MY2027 e então encaminhar MY e produto; manter todos os vínculos pendentes enquanto houver mais de um alvo elegível ou uma identidade ausente.

## Contrato da fila

A ação administrativa aceita apenas o UUID da execução de origem. O RPC exige uma execução de importação concluída, com origem e versão de workflow esperadas, emitida no caminho protegido de worker. A carga mantém os agrupamentos existentes e registra findings, evidências e casos na fila do Spec Agent. O servidor calcula fingerprints, confere URL, identidade, MVS e timestamps e revalida um alvo canônico antes de emitir escolhas executáveis. Evidência bruta abre caso de revisão. Opções de escrita dependem de atestação canônica armazenada pelo servidor. Repetições com o mesmo conteúdo reutilizam a revisão e casos terminais ficam fechados. A integração de um importador confiável com a captura consolidada ainda é necessária para operação hospedada.

## Validação local

PostgreSQL 17.6 em contêiner descartável sem rede, com 18 tabelas públicas relevantes extraídas dos catálogos de QA via SELECT, 127 constraints, grants, índices, RLS, políticas e funções relevantes. Os triggers de bootstrap de MMV e FIPE ficaram fora da reprodução. Falta validar com um dump completo de schema e executar os escritores legados simultaneamente à revisão.

| Cenário | Resultado |
| --- | --- |
| Administrador e permissões | Ator vendedor recusado, sessão autenticada comum sem EXECUTE. |
| Aprender, Vincular, Ambos e Rejeitar | Efeitos esperados em alias global, produto individual e evento. |
| Replay, stale e evidência adulterada | Replay idempotente, revisão e fingerprint desatualizados recusados, hash alterado recusado. |
| Concorrência | Duas sessões com a mesma chave em Rejeitar retornaram a mesma decisão. A segunda executou replay. |
| Rollback | Ambos com alias conflitante preservou o produto e não materializou o vínculo. |
| Tipos e elegibilidade | Binário, número e escala aceitos em alvos elegíveis. Unidade incompatível, família ausente e FIPE não confirmada recusadas. |
| Lote real, sem escrita canônica | 104 casos, 104 replays idempotentes e zero seleções executáveis. |

TypeScript, build, lint dos arquivos TypeScript alterados e 121 testes focalizados passaram. As verificações globais ainda apontam seis erros de lint em core, 13 testes de core com falha e 996 arquivos fora do padrão de formatação. A comparação histórica encontrou seis erros de lint, 12 falhas de teste e 956 arquivos de formatação na base comparada. Os resultados com contagens diferentes permanecem pendentes de classificação.

## Piloto proposto

Manter `CANONICAL_SPEC_REVIEW_ENABLED=false` até autorização explícita, validação de esquema e aprovação dos alvos de teste. Registrar caso, revisão, ator, fingerprint e contagens iniciais. Executar uma vez por cenário com administrador identificado, conferir eventos e repetir a solicitação com a mesma chave.

| Cenário | Verificação esperada |
| --- | --- |
| Aprender alias binário global | Um alias aprovado, um evento e zero vínculos de produto. |
| Vincular spec tipado a um único MMV | Um único vínculo com produto e MY confirmados, tipo e valor corretos e quatro MMVs restantes intactos. |
| Ambos com conflito | Rejeição transacional, nenhum novo alias, vínculo ou evento de sucesso e estado do caso preservado. |

Interromper diante de diferença de identidade, escopo, valor, auditoria ou comportamento de replay. Desabilitar a ação caso tenha sido ativada com aprovação e preservar evidência do incidente para revisão antes de qualquer correção.
