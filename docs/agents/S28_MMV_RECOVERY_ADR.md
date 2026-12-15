# ADR 28 · Recuperação do MMV Discovery em QA

15/12/2026 · Complementa [admissão financeira](S28_FINANCE_ADR.md).

## Incidente

O job `66b67e70-3c1b-4361-8ce0-776c05c533eb` do T-Cross Urban usou a revisão 643. A reserva `db0e18b1-9815-485a-9de9-f233baf26922` reteve US$ 0,002021. Tempos em São Paulo.

| Evento | Hora |
| --- | --- |
| Claim | 12:00:01,453 |
| Reserva criada | 12:00:02,585 |
| Única decisão ALLOWED | 12:00:02,917 |
| DNS e fluxo de saída para endereço da OpenAI | 12:00:02,995 a 12:00:03,412 |
| FAILED | 12:00:03,678 |

No Worker 0c78a9f9, executeFlightReview escolhia OPENAI_API_KEY diretamente. A variável dedicada existia no serviço. O catch descartou o erro e chamou finish(null). O contexto de diagnóstico externo não recebeu exceção. Há um único POST de finalização com 200 nos logs do Supabase. Não houve tentativa observável de liquidar recibo válido seguida de outra chamada de finalização. O intervalo exclui o esgotamento do timeout de 90 segundos. O status HTTP do provedor, eventual erro de autenticação, conteúdo da resposta e request ID não foram registrados. O tráfego de rede não comprova geração.

Sem eventos de uso da aplicação, amostras de usage ou costs do provedor ou evidência de conciliação. Nenhuma credencial administrativa disponível no ambiente de execução. Uma busca só pela chave MMV não cobriria a credencial efetivamente selecionada. Manter UNKNOWN e impedir reenvio do escopo `273dadd70c57f3089c3347d5f77ffac12f47be39cf6dc6aa91cce4b86b6347a1`. Aplicar o [procedimento existente](S27_QA_PROVIDER_COST_ATTRIBUTION.md) se surgir prova atribuível.

## Decisão

O Worker usa requireAgentOpenAiApiKey para MMV_DISCOVERY sem fallback. Usa o UUID do job como X-Client-Request-Id. Guarda apenas metadados permitidos no diagnóstico, sem cabeçalhos de autorização, texto bruto de erros ou corpo da requisição nos logs. As etapas distinguem configuração, reserva, corpo, Gate, transporte, HTTP, parsing, resposta e uso. A Web exibe os identificadores, tokens, custo estimado e estado da reserva na área de Orçamento.

O corpo autorizado continua idêntico ao reservado. O ledger e o gate de envio permanecem únicos. O checkpoint é vinculado ao job e ao claim e não aceita substituição. A gravação do recibo antecede a liquidação. As retentativas repetem somente operações de banco. O poll existente recupera o recibo após cinco minutos de abandono, inclusive com o Gate desligado. Se a resposta se perder antes da gravação, a autorização consumida impede outro POST. A ausência de envio autorizado permite PROVEN_NOT_SENT. Um HTTP sem uso ou comprovante financeiro não permite inferir custo zero. Uso válido é liquidado mesmo se a resposta incompleta não gerar parecer. O custo é calculado a partir dos tokens, sem representar confirmação da fatura.

## Próxima janela

Revisão 644, somente Volkswagen e MMV Discovery, SUPERVISED, pausa OFF, Gate OFF, 2x/dia a partir das 00h BRT, Auto run OFF, concorrência 1. Tetos em US$ de 10 mensal, 0,10 diário, 0,10 por agente e 0,10 por job.

Os findings `76467046-59cd-468b-9584-07062a7d942b` e `e55a8632-75dc-4182-936e-e08ea56c8850` têm duas versões oficiais, dois motores e o mesmo par de produtos ativos sem vínculo, 1073 e 1074. Agrupar os dados do mesmo run para comparar Tera 1.0 MPI e 170 TSI com MPI MT e TGDI MT. A origem do ano 2026 é o catálogo. Não atribuir MY ao fabricante. A análise é consultiva e não cria vínculo, produto ou downstream. A reserva prevista é de US$ 0,002313. A habilitação pertence ao PO na Visão Geral. Desligar o Gate após a janela, pois o agendamento é recorrente.

## Verificação

28 testes focados de Worker e credenciais e 54 de Web. PostgreSQL local em memória com dados sintéticos, claim de teste, funções de admissão e ledger e sem chamada externa. Verificados os quatro tetos, isolamento de marca e agente, Gate OFF, duplicação, ausência de recibo, checkpoint repetido e recuperação de claim vencido. Uso simulado de 500 tokens de entrada, dos quais 100 em cache, e 100 de saída. Uma liquidação de US$ 0,000330. Em QA, consultas reais confirmaram o fingerprint anterior, o novo candidato e o bloqueio. Pendente validação do POST autorizado e da fatura.
