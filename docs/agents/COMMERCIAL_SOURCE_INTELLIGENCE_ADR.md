# Inteligência de fontes comerciais multimarcas — QA

29/12/2026. Continuidade do Flight 696 e do Worker existente.

## Auditoria e causa raiz

Watcher entrega pistas e não preço confirmado. Brand Connector já conhece
domínios oficiais e seeds, mas sua expansão prioriza folhas de modelos e exclui
parte das campanhas/condições. Source Monitor normal percorre entradas fixas;
seu `extractSourceDocument` escolhe o primeiro main/article. Isso descarta preço
em seções posteriores e estado JSON que `sourceText` remove. Os snapshots
preservavam hash, mas não um artefato recuperável da resposta. O Price Flight
analisa esses documentos incompletos e o checkpoint negativo não cobre outras
estratégias. O extrator legado também contém perfis de fabricante; a nova camada
comercial genérica não depende deles.

## Decisão

Compatibilidade de revisão: o contrato normalizado PRICE_REVIEW_CONTRACT_V1 mantém
a assinatura da RPC consumida pela Web e pela decisão transacional. Commercial
Source deriva prova de bytes originais verificados e seção da versão; o painel
legado conserva seu verificador. Provas anexas não alteram o finding nem aprovam
preços. Detalhes em [Commercial Price Review Compatibility](COMMERCIAL_PRICE_REVIEW_COMPATIBILITY.md).

Atualização após piloto: agregar conectores de aliases da mesma marca sem ampliar
domínios; consolidar capturas antes de gerar revisão; limitar excerpt a 1.000
caracteres preservando conteúdo integral. Snapshots comerciais ficam isolados das
entradas de Spec/MY. Price usa seu relógio, não o do Brand Connector. Chromium
está instalado somente no Worker QA; o browser permite GET/HEAD. O poll faz uma
única passagem do planejador e deixa novos jobs para o próximo claim com as
mesmas validações. Recibos e pendências no relatório de resultados.

Separar descoberta, captura, extração e identidade. Um módulo puro de core
produz evidências comerciais e reconcilia candidatos usando identidades já
canônicas, sem criar MMVs ou inferir MY de URL. O coletor do Source Monitor
expande seeds por links internos/sitemaps/JSON público, com domínios autorizados,
robots, redirects limitados, rate limit, backoff e limites de bytes/páginas/tempo.
HTML completo, JSON-LD, estado JSON, JSON público e PDF têm recibos separados.
Browser controlado é uma capacidade injetável; indisponibilidade é explícita,
nunca simulação de renderização ou contorno de anti-bot.

Preservar o artefato comprimido com hash e proveniência. Capturas e candidatos
ficam vinculados ao job/run do Worker. O Price passa primeiro pelo coletor
determinístico; investigação paga continua pelo Gate, reserva e ledger existentes.
Não há novo agente, serviço ou rota de despacho. Descobertas não reescrevem
automaticamente as URLs verificadas do Brand Connector.

MSRP promocional/condicionado da fabricante é elegível com termos e vigência;
parcelas, bônus, FIPE, sinal e acessórios são categorias separadas. Identidade
ou MY incertos geram candidatos de revisão sem publicação. Resultados negativos
descrevem cobertura e condição de retry, sem concluir que não existe preço
publicado em toda a web. Fingerprints ignoram timestamps e incluem conteúdo e
versão da estratégia. Mudanças relevantes reabrem somente o escopo afetado.

QA apenas. Não modificar produtos, MMVs, FIPE, MY, Specs, preços publicados,
arquivo, finanças históricas, UNKNOWN ou Flight 696. Rollback restaura o
planejador anterior e o Worker anterior, preservando artefatos e recibos.
