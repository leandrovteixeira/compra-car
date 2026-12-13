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

**Validação visual PENDENTE:** a skill Computer Use atual e o navegador conectado retornam `failed to start helper ... os error 3`. Houve uma tentativa de recuperação documentada, sem automação alternativa ou bypass. SSR/API não são apresentados como homologação da UX.

## Piloto operacional real

Escopo preparado: Ford, transporte determinístico do Brand e MY por evidência existente, com FIPE em cache. Os três candidatos MY elegíveis após a correção são Ranger Chassi MT, Ranger Chassi AT e Raptor. Elegibilidade de pesquisa não afirma MY2027 para a Raptor nem aprova findings.

Scripts revisáveis em `scripts/agents/test/s28d-operational-pilot-start.sql` e `s28d-operational-pilot-restore.sql`. Usam os RPCs e a fila existentes. Começam com todos os agentes OFF e um job oficial do Brand QUEUED, demonstram bloqueio, liberam o agente e só depois habilitam FIPE/MY. Guardam baseline, origem da operação e envelope de zero chamadas. O encerramento restaura DISABLED, pausa, Gate OFF e os switches anteriores. Não há autorização por job ou aprovação humana fabricada.


## Operação pela UX

1. Em Políticas, buscar uma marca e ligar seu switch; ligar os agentes elegíveis.
2. Na Visão Geral, escolher o modo autorizado e retirar a pausa. Gate pode permanecer OFF para os caminhos determinísticos.
3. Acompanhar Orquestração e seus motivos reais de bloqueio. Decisões humanas continuam somente em Revisões.

Não habilitar caminhos pagos sem admissão funcional. Limites permanecem US$ 10/mês, US$ 1/dia, US$ 0,50/agente/dia e uma execução simultânea. Produção e Legacy intocados.

## Fechamento operacional verificado

QA Web: deployment `0759f64b-278b-43d4-bbad-85b2111ae1e6` SUCCESS, codigo fixado em `97f7c80ae9d315c356d89e45b203fd452fd30b95`, publicado em 13/12/2026 as 15:26 BRT; healthcheck OK. Worker preservado em `0da539fb-d633-4b97-80a8-a7e8d0e3bf17`, codigo `43034738`. Migration QA `20261213181007_qa_s28d_simple_policies_dispatch.sql` aplicada.

Piloto via API auditada existente, sem cliques homologados da UX. Job Brand/SOURCE_MONITOR `8ec600b4-2c12-48a1-9790-7e7a0c9b5f55`: QUEUED com AGENT_DISABLED; apos ON, iniciado pelo Worker as 15:27:37 e COMPLETED as 15:27:47 BRT. Oito fontes verificadas: 3 baselines HTTP 200, 5 indisponiveis registradas como 599 e nenhuma fonte alterada. Sem monitor duplicado no mesmo fingerprint.

FIPE recente foi reutilizada. Os tres MY Ford ja COMPLETED possuem exatamente a evidencia atual e nao foram repetidos:

| MMV | Job MY anterior reutilizado |
| --- | --- |
| Ranger XL Chassi MT | `c5b1695a-964d-4fc1-9392-062a2865a98c` |
| Ranger XL Chassi AT | `d769e7de-627b-412d-80e3-fd75c7732e5b` |
| Ranger Raptor | `b562de2c-5382-4741-8baf-2e0356eaf5db` |

Resultado incremental: 1 job Brand novo; 0 novos jobs FIPE/MY/Spec/Price, 0 findings novos e nenhuma decisao canonica. Comprovados despacho real e reuso idempotente; nao se afirma nova cadeia multietapas nem enriquecimento canonico. Raptor MY2027 continua sem evidencia correspondente.

Final confirmado: revision=126, DISABLED, paused=true, Gate OFF, Ford OFF, nenhuma marca ON, oito switches globais restaurados e 0 jobs abertos. Probe real do adapter: 29 marcas, 12 jobs Spec Jeep historicos concluidos e 0 incidentes de replanejamento.

Custo de inferencia do piloto US$ 0: nenhum envio OpenAI ou reserva nova; contador de decisoes de envio permaneceu 28. Todas as 63 reservas preservadas: hash `md5(jsonb_agg(to_jsonb(reserva) order by id)::text)` igual a `5ab2ac3e6b8337ebaac61dbe006121b5`. Tres UNKNOWN especificas do Price somam US$ 0,009131, sem liquidacao/reenvio. Outras UNKNOWN historicas nao foram conciliadas nesta entrega. Limites preservados.

Validacao: 52 testes Web + 9 adapter + 14 planner passaram; gate remoto incluiu 4 startup (79 testes) e build. Typecheck dos nove pacotes, lint alterado e build passaram (retry apos falha externa next/font). Gates globais continuam com divida em codigo nao alterado: lint em core/test/mmv-generation-integration.test.ts; core com 10 testes falhando e 1112 passando; format aponta 248 arquivos. diff-check limpo e Legacy preservado.

Bloqueios: cinco fontes indisponiveis; ambiguidades Ford precisam de evidencia nova ou decisao legitima. Brand/MMV pagos, NG e Watcher AI exigem contrato financeiro aplicavel. Nao forcar fingerprints/repeticoes. GO tecnico QA para caminhos demonstrados; homologacao visual PENDENTE porque Computer Use nao inicia (os error 3). API/SSR nao substituem validacao visual.
