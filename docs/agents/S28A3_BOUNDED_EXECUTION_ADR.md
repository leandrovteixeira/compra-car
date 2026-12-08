# ADR — Envelope de execução 28A.3

## Decisão

Contar entrada com a API Responses input_tokens, incluindo modelo,
instruções, payload e schema. A contagem deve ser validada com a
credencial QA antes de habilitar execução. O envelope textual recusa
ferramentas e multimodal e congela a requisição JSON antes da autorização.
O executor usa a cópia congelada e registra seu hash SHA-256.
Uma tentativa iniciada não é repetida. A autorização persistida também
impede nova tentativa do mesmo job. A política efetiva deve ser novamente
verificada antes do envio. Uma revisão nova ou pausa bloqueia trabalhos
ainda não autorizados. Trabalhos já enviados conservam sua reserva.

O teto anterior de US$ 1,05264 vem de 1.050.000 tokens ao preço
conservador de US$ 1/M mais 1.100 tokens de saída a US$ 2,40/M.
Ele usava toda a capacidade do modelo sem medir o pedido. Para uma política
de verificação com 20.000 tokens incluindo margem, uma chamada, nenhuma
ferramenta e 1.100 tokens de saída, o teto matemático é US$ 0,02264.
Com margem de 20%, a contagem deve ser de até 16.666 tokens. A fixture de
10.000 tokens medidos resultou em US$ 0,01464. Esses valores são condicionais
e não constituem medição do provedor.

## Estado

| Agente | Estado da admissão 28A |
| --- | --- |
| Price compacto | Adaptador suporta envelope injetado. Wiring do worker, contador real, modelo fixado e medição com schema pendentes |
| Price geral | Bloqueado. Ladder, ferramentas e exposição acumulada pendentes |
| Brand, MMV e MY | Bloqueados. Busca, polling e múltiplas chamadas precisam de limites |
| Spec | Bloqueado. Entrada multimodal e fragmentação ainda não suportadas pelo envelope |
| Watcher, geração e batch | Fora da admissão até integração |

A migração local registra revisões imutáveis, autor e motivo. Os tetos
global, diário e por agente, a concorrência e a pausa têm campos e checks.
O RPC só cria propostas pausadas em sombra. O perfil JSON ainda exige
validação semântica e ligação com a admissão em runtime. Prioridades
P0–P3 estão no contrato do planner. As tabelas ainda não foram aplicadas.

**NO-GO** para o Price compacto supervisionado até confirmar que o endpoint
de contagem inclui o schema integral, registrar a tarifa e os limites na
política efetiva e validar ligação entre worker, reserva, autorização e envio.
Não há autorização para chamadas pagas ou execução autônoma.

## Regressão

Na 28A.4, o Price CLI recebe o envelope do worker. O contador invoca
`responses.inputTokens.count` com modelo, instruções, payload e schema
da cópia congelada. A transação de pré-envio compara a revisão vigente,
pausa, status e `claimed_at`, reserva e grava a autorização com o hash.
Uma pausa efetivada antes dessa transação bloqueia o envio. Uma pausa
posterior não cancela uma tentativa já autorizada. O sistema mantém a
reserva em UNKNOWN se não houver confirmação financeira.

O contador oficial foi integrado sem chamada ao provedor nesta etapa.
O PostgreSQL QA exercitou o caminho pausado, claim divergente e bloqueio
pela exposição histórica, com rollback. A admissão lê os tetos e slots
da revisão persistida. O RPC de edição ainda grava somente revisões
pausadas em sombra. O fluxo autorizado de ativação continua pendente.

O pacote core está intacto em relação a `ff5b852a0ccf0af25e2a6a9e277a437c8e862655`.
Vitest em threads reproduziu dez falhas com 1.572 aprovações no core:
administrative-product-specs, agent-platform, engineering-brand-agent-replay,
mmv-body-version-classification, mmv-discovery-identity, mmv-platform-mapper,
mmv-product-reconciliation, new-product-check-agent, price-agent e
product-reconciliation. A diferença para as 12 falhas anteriores precisa
ser reproduzida com o mesmo executor; o total isolado não identifica causa.
O PostgreSQL QA validou revisão em sombra, stale, pausa e permissões
em uma transação revertida.
