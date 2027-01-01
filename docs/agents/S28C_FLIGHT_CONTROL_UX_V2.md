# Flight Control 28C — revisão UX v2

## Decisões

| Área | Implementação e fonte |
| --- | --- |
| Visão geral | Oito boxes. Últimos runs em Agent Platform e Watcher, fila em Agent Jobs, Watcher e handoffs. Saúde deriva do resultado observado. O modo do gate só informa operação. Esgotamento de handoff é intervenção crítica no recorte. |
| Orquestração | Recibos 28B, Agent Jobs, runs e delegações existentes. Filtro por agente a partir dos boxes. A política de QA atual não oferece recibos 28B. |
| Catálogo | Busca imediata com o combobox de veículos, uma linha por MMV e detalhe por MY. A ordenação é feita no recorte paginado. Progresso de etapas é distinto da cobertura de specs, que exige inventário aplicável completo. |
| Orçamento | Controles somente leitura. Escalas monetárias começam em 1.000, 30 e 10 e acompanham valores vigentes maiores. A concorrência usa escala provisória enquanto não há elegibilidade paga comprovada. Ledger deduplica pelo ID de reserva e usa conciliação atribuída quando disponível. |
| Políticas | Execução global, planejamento, configuração individual e governança. Histórico vem da revisão persistida. Parâmetros sem valor observado são indisponíveis e FIPE não recebe parâmetros OpenAI. |
| Exceções | Classificação determinística por código e dados persistidos. Custos sem atribuição e pausas financeiras aparecem para acompanhamento. Findings canônicos permanecem em Revisões. |

O banco QA apresentou sete handoffs do tipo RESOLVE_MMV_IDENTITY originados de PRODUCT_YEAR para MMV_DISCOVERY, todos QUEUED e com dispatch_enabled=false. A migration 20261029133259 registra observações POSSIBLE_NEW_MMV de runs PRODUCT_YEAR encerrados. Ela normaliza marca, modelo e versão e agrega observações pela chave semântica. O encaminhamento representa reconciliação da identidade requerida pelo Ano-modelo. Não é uma execução de MMV, aprovação canônica, reserva ou autorização de inferência.

## Limites da homologação

- O contrato de reservas não fornece saldos inicial e final por evento. Esses campos permanecem indisponíveis. O saldo atual por orçamento é exibido separadamente. Consumo atribuído não representa a fatura integral do provedor.
- A ausência do planner 28B impede verificar a elegibilidade paga, o próximo agente e motivos transacionais de algumas etapas. A cobertura sem denominador e histórico sem evidência de escopo permanecem indisponíveis.
- A revisão é local. O navegador usa replay de leituras QA, autenticação de teste e acesso externo bloqueado. A sessão real da Web publicada e a comparação visual em QA permanecem pendentes.
- Nenhuma configuração de políticas, outra fila ou contrato financeiro foi criado. A publicação em QA depende de autorização específica.

## Validação local

O Playwright percorreu as seis áreas a 1440, 768 e 390 px, sem rolagem horizontal na página. Exercitou autocomplete, quatro ordenações, estado vazio, abertura e fechamento dos drawers e acesso a Revisões. Admin e Master locais acessaram a interface somente leitura. Perfis Public e visitante ficaram fora do workspace.

Os 18 testes focados e o lint dos arquivos alterados passaram. A comparação da suíte ampla com o commit publicado não identificou falhas novas. As verificações globais de lint e formatação ainda apontam problemas fora da revisão.
