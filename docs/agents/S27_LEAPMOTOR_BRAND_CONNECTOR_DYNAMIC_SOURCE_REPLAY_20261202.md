# Sprint 27 — Brand Connector configurator discovery (Leapmotor BR)

Data: 2026-12-02; ambiente: Compra Car QA / Staging; **somente discovery / review**.

## Falha reproduzida

O run original `fcbed934-1e98-4a3b-8291-8aedc5ca1e18` identificou 8 URLs, com `b10.html` e `c10.html` classificados indevidamente como CONFIGURATOR. A expansão antiga não verificava os links `/b10/monte.html`.

## Correções entregues

- Descoberta genérica de URLs de configuradores em `<a href>` e rotas embutidas em HTML/JS (sem executar scripts).
- URLs com fragmento `#versao` são normalizadas para a URL do recurso, **sem presumir seleção da versão**; URLs externas e parâmetros de query não são promovidos.
- Verificação HTTP limitada de configuradores de domínios oficiais já sustentados por evidência. `b10.html` e `c10.html` deixam de ser contabilizadas como configuradores.
- Replay do Brand Connector aceita sementes oficiais opcionais fornecidas no job, submetidas às mesmas verificações; reutiliza run de pesquisa anterior, sem nova chamada de IA.
- Telemetria `configuratorsDiscovered`, `configuratorsHttpVerified`, `configuratorsVariantVerified` reaproveita `agent_runs.summary`; nenhuma tabela ou agente adicional.
- O finding não é ativado automaticamente como connector; status de conteúdo permanece `VERSION_SELECTION_UNVERIFIED`.

## Execução real

Job: `999b6425-22db-4690-9431-38b4f20e830c`. Run: `ada279c4-505b-44b0-af76-b2674919b726`, `COMPLETED`.

| Métrica | Resultado |
|---|---|
| Configuradores descobertos | 2 |
| Configuradores verificados por HTTP | 2 |
| Variante com itens de série verificados | **0** |
| Chamadas de IA adicionais | 0 |
| Requisições HTTP contabilizadas | 7 |
| Produtos canônicos alterados | 0 |

Fontes confirmadas como *entry points*, não como provas de equipamentos do REEV:

- https://www.leapmotor.com.br/b10/monte.html
- https://www.leapmotor.com.br/c10/monte.html

## Critério para a etapa seguinte

Validar estado de seleção `B10 Ultra-Híbrido` via navegador/API oficial; capturar **Itens de Série** associados a essa variante, com URL, seleção e hash, e só então encaminhar ao Spec Agent. O BEV é a seleção padrão e não pode alimentar o REEV. Exigir a mesma verificação para MY/mercado. Não interpretar simples download da página como validação de versão ou equipamentos.

O piloto comprova descoberta e verificação de fontes; **não comprova extração dinâmica de equipamentos**. Não liberar automação canônica ou produção.
