# Sprint 28D — Políticas simples e operação incremental

13/12/2026. Branch `feat/s28d-policy-orchestration`. Somente QA.

## Entrega funcional

Políticas tem duas listas: oito agentes e marcas conhecidas com busca. Cada linha apresenta nome, estado e switch. Não há drawer, expansão, menus, links de configuração, justificativa ou confirmação por switch. A alteração é otimista, salva imediatamente, apresenta feedback e reverte em erro; conflito de revisão recarrega o estado vigente. A busca é preservada durante o refresh.

O servidor deriva o operador da sessão, exige Admin/Master, valida QA e usa a revisão esperada. O RPC de switch compõe os gravadores auditados existentes. Ligar uma marca ainda não configurada deixa seus agentes disponíveis aos switches globais, sem um segundo OFF escondido em modo/matriz. Configurações granulares explícitas anteriores permanecem no backend e aparecem resumidas no estado da marca. Nenhum switch abre o Global AI Gate ou altera orçamento.

Gate, modo e pausa continuam exclusivamente na Visão Geral. O histórico foi mantido ali, recolhido, para preservar o link de revisão ao retirar a governança de Políticas. O restante do Flight Control foi preservado; Orquestração recebeu apenas o motivo de bloqueio de jobs reais QUEUED e o alias do transporte determinístico do Brand.

## Diagnóstico concreto

| Causa | Natureza | Tratamento |
| --- | --- | --- |
| Revisão 98 DISABLED/pausada, Gate OFF e nenhuma marca habilitada | Configuração legítima | Preservada no deploy; piloto separado e autorizado, sem inferência paga |
| Marca ON ainda exigia modo e oito seleções adicionais | UX/implementação | Switch direto produz estado operacional coerente; granularidade anterior explícita permanece visível no status |
| `brandPlanner.enabledStages` concorria com os oito switches | Implementação | Switches passam a ser a fonte de admissão; lista antiga é metadado de planejamento |
| Qualquer QUEUED impedia planejar outro trabalho, mesmo quando seu agente/marca estava OFF | Implementação | Bloqueio global usa somente RUNNING ou QUEUED efetivamente elegível; prioridade P0–P3 no claim |
| Findings MY/Price/Spec entravam no bloqueio de identidade FIPE | Implementação | Somente revisões de identidade a montante bloqueiam FIPE; downstream independente não gera pausa da marca |
| Brand não tinha trabalho determinístico no ciclo | Implementação | Reuso do transporte existente SOURCE_MONITOR para conectores oficiais ativos, fingerprint e freshness de 24h |
| Monitoramento podia consumir eventos e acionar pesquisa subsequente fora do envelope demonstrado | Contrato operacional | Observação zero-provider mantém eventos disponíveis e não dispara pesquisa paga implicitamente |
| Paid genérico podia alcançar o Worker antes de admissão comprovada | Implementação | Fora dos lotes existentes, claim pago exige Gate e reserva PENDING do próprio job; caminhos gratuitos ficam separados |
| Fonte técnica, identidade, decisão humana ou contrato financeiro ausentes | Dependência legítima | Continua bloqueante apenas no escopo afetado; sem simular decisões ou inventar dados |

## Fluxo efetivo

O mesmo Worker `43034738` e `agent_jobs` continuam em uso. As correções entram pelos RPCs de planner/materializador/claim existentes; não há nova fila ou orquestrador. Marca/agente OFF impedem novos claims. Um job iniciado pode concluir. Um job bloqueado não impede MMVs independentes.

O monitoramento do Brand usa o conector qualificado existente, normalização/hash, ETag/Last-Modified e eventos de mudança já implementados. Mesmo fingerprint em menos de 24h não agenda outro monitoramento. Nova observação de fonte não é autorização financeira nem decisão canônica.

FIPE recente pode ser reaproveitada pelo MY determinístico. Conclusões/revisões/evidências reavaliam somente os escopos afetados, com checkpoints e chaves existentes. Spec e Price mantêm dependências próprias. Jobs concluídos sobre o mesmo fingerprint não são reenviados. Backpressure continua restrito a nova descoberta; atualização essencial de fonte existente não espera esvaziar todas as Revisões.

## Validação

- Testes de switches: identidade da sessão, QA, permissões, revisão stale, entrada inválida e resposta de falha para reversão visual.
- SSR: duas listas, exatamente oito agentes, um switch por marca, sem modais/expansões/links e sem campos administrativos.
- PostgreSQL 17 descartável: estado efetivo, marca isolada, oito defaults, idempotência, auditoria, limites e concorrência entre duas sessões.
- QA real com rollback e papel do Worker: enqueue real não visível fora da transação, agente OFF bloqueia, ON permite o transporte determinístico, job pago sem admissão é recusado. O teste respeita o trigger real de admissão.
- Regressão de planner, políticas e reconciliação existente; typecheck e build.
- A primeira tentativa local de build falhou na resposta de fontes de `next/font`; o retry compilou sem alterar dependências ou design system.
- Lint/test/format globais têm falhas em código não alterado; resultados finais e deployment serão registrados após publicação.

**Validação visual PENDENTE:** a skill Computer Use atual e o navegador conectado retornam `failed to start helper ... os error 3`. Houve uma tentativa de recuperação documentada, sem automação alternativa ou bypass. SSR/API não são apresentados como homologação da UX.

## Piloto operacional real

Escopo preparado: Ford, transporte determinístico do Brand e MY por evidência existente, com FIPE em cache. Os três candidatos MY elegíveis após a correção são Ranger Chassi MT, Ranger Chassi AT e Raptor. Elegibilidade de pesquisa não afirma MY2027 para a Raptor nem aprova findings.

Scripts revisáveis em `scripts/agents/test/s28d-operational-pilot-start.sql` e `s28d-operational-pilot-restore.sql`. Usam os RPCs e a fila existentes. Começam com todos os agentes OFF e um job oficial do Brand QUEUED, demonstram bloqueio, liberam o agente e só depois habilitam FIPE/MY. Guardam baseline, origem da operação e envelope de zero chamadas. O encerramento restaura DISABLED, pausa, Gate OFF e os switches anteriores. Não há autorização por job ou aprovação humana fabricada.

Execução, IDs, resultados e restauração: **PENDENTE após publicação QA**. Nenhum resultado de mock é contado como execução operacional.

## Operação pela UX

1. Em Políticas, buscar uma marca e ligar seu switch; ligar os agentes elegíveis.
2. Na Visão Geral, escolher o modo autorizado e retirar a pausa. Gate pode permanecer OFF para os caminhos determinísticos.
3. Acompanhar Orquestração e seus motivos reais de bloqueio. Decisões humanas continuam somente em Revisões.

Não habilitar caminhos pagos sem admissão funcional. Limites permanecem US$ 10/mês, US$ 1/dia, US$ 0,50/agente/dia e uma execução simultânea. Produção e Legacy intocados.
