# Conciliação financeira QA

O contrato do PR #34 registra evidência de liquidação e oferece uma lista
de reservas UNKNOWN. A API OpenAI Costs devolve buckets diários, com
dimensões como projeto, chave e item de cobrança. Nenhuma delas contém o
job ou a execução do Bootsy. Tokens e buscas de Usage são telemetria.
Uma chave dedicada a um agente continua podendo atender múltiplos jobs.

No Flight Control, a seção Custos e limites consulta o snapshot compartilhado.
O status UNKNOWN e o ID da reserva orientam a triagem. A coluna de valor
liquidado reproduz o ledger com a fonte da liquidação, inclusive rótulos
legados. Uma estimativa permanece na coluna de estimativa.

## Procedimento de exceção

1. Abrir a reserva no Flight Control e identificar job e run pelo vínculo
   explícito, quando houver. Preservar a reserva se o vínculo for inferido.
2. Obter evidência financeira verificável que identifique a execução.
   Registrar referência, origem, montante USD e operador quando aplicável
   pelo RPC de evidência do PR #34. Conferir o recibo e o novo saldo.
3. Manter UNKNOWN em caso de atribuição ambígua, ausência de evidência,
   timeout ou falha da coleta. Uma resposta vazia nunca comprova custo zero.
4. Para automatizar a atribuição com agregados, é necessário provar uma
   janela exclusiva por execução, cobrir todas as linhas e páginas e
   confirmar o fechamento da janela financeira. Essa exclusividade não
   existe no contrato operacional QA atual. Até haver evidência atribuível,
   nenhuma reserva é liquidada automaticamente.

Referência: https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs
