# 28A.2 — Calibração financeira QA

Amostra de `agent_ai_usage_events`, agrupada por agente e pelo primeiro
identificador disponível entre job, run e intended run. Recibos órfãos
entram isoladamente. Valores são estimativas registradas, em USD.
Faltam cache e cobranças confirmadas atribuíveis em parte do histórico.
P95 usa percentil discreto e é descritivo.

| Agente | Execuções | P50 | P95 | Máximo | Máx. chamadas / entrada / saída / buscas | Reserva atual |
| --- | ---:| ---:| ---:| ---:| --- | --- |
| Brand | 9 | 0,038071 | 0,074242 | 0,074242 | 1 / 47.210 / 4.000 / 6 | até 2 |
| MMV | 10 | 0,080551 | 0,491530 | 0,491530 | 5 / 110.075 / 9.949 / 12 | até 2 |
| MY | 7 | 0,025154 | 0,063052 | 0,063052 | 1 / 48.708 / 5.146 / 5 | até 0,20 |
| Spec | 20 | 0,011619 | 0,031574 | 0,044707 | 1 / 28.715 / 6.478 / 0 | até 2 |
| Price | 13 | 0,034555 | 0,384431 | 0,384431 | 9 / 121.861 / 3.863 / 16 | até 2 ou 0,03 no compacto |
| Watcher e modalidades fora do worker | — | — | — | — | Fora da amostra compartilhada | Gates próprios |

### Limites demonstráveis e pontos abertos

| Caminho | Modelo e controles encontrados | Máximo admitido para 28A |
| --- | --- | --- |
| Brand | Luna, saída 6.000, timeout 120 s, SDK sem retry; web search sem teto explícito no pedido | Bloqueado |
| MMV | Luna e Sol, pesquisa, adjudicação, polling de operações em background; SDK sem retry nos clientes inspecionados | Bloqueado até limitar chamadas, ferramentas e retomada |
| MY | Luna, lookup com web e polling; SDK sem retry | Bloqueado até limitar ferramentas e exposição por etapa |
| Spec | Mini 5.4, PDF, vocabulário, HTML e XLS, saída 8.000 a 16.000 conforme caminho; SDK sem retry; falta limite verificável de entrada multimodal | Bloqueado |
| Price geral | Luna, Terra e Sol, ladder, web e múltiplas chamadas; SDK sem retry, saída padrão 1.800 na reconciliação | Bloqueado |
| Price compacto | Luna, uma chamada sem ferramentas ou retry, corpo 18.000 caracteres e saída 1.100. Tier padrão explícito | US$ 1,05264 com contexto integral e maior tarifa documentada de cache write. Excede os tetos aplicáveis. Bloqueado até demonstrar entrada máxima menor |
| Watcher AI | Extração de notícias e lançamentos com modelo configurável, 400/550 de saída e zero retry SDK nos adaptadores; orçamento do loop separado | Fora da autonomia 28A |
| Geração visual, batch e CLIs | Visão com saída 1.000 e SDK sem retry, batch e CLIs têm configurações próprias | Fora da autonomia até migração ao contrato |

O cálculo conservador do compacto usa 1.050.000 tokens de contexto,
US$ 1/M para a maior tarifa de cache write e US$ 2,40/M de saída longa.
O cálculo não representa fatura nem autoriza aumento de teto.
[Modelo Luna](https://developers.openai.com/api/docs/models/gpt-5.6-luna)
· [Tarifas](https://developers.openai.com/api/docs/pricing)

Para liberar um caminho, limitar a requisição completa, incluindo
instruções, schema e conteúdo de ferramentas. Fixar modelo e tier,
contabilizar todas as tentativas e usar o maior preço aplicável.
Timeout após envio retém a exposição e impede retry do mesmo job.
Persistência de overage usa referência e operador, mantém a reserva original
e aplica a maior exposição uma única vez.

## Continuação

O planner futuro usa marca para planejamento e MMV/MY para processamento.
Checkpoint deve guardar fragmento, hash da evidência e estado de envio.
Só consolidar a proposta final após cobertura esperada e validação dos
fragmentos. Checkpoint persistido e retomada do worker ainda não integrados.

**NO-GO.** Coleta real, mapeamento de chaves e rotação exigem credenciais
administrativas autorizadas. Reservas históricas incertas ficam retidas.
