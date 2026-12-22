# 28H · Revisões de preço no QA

22/12/2026 · Web QA · Migração 20261222142458 no Staging. Requer as migrações 28H do worker já aplicadas ao QA.

A projeção aceitava apenas texto em proposal.amount e comparava observedAmount diretamente com a quantia formatada. O painel oficial entrega números JSON. O normalizador agora aceita número e texto decimal válido e compara ambos em centavos, independentemente da confiança. Moeda inválida, valor ausente, ambiguidade ou divergência continuam bloqueando a aprovação.

A lista e o detalhe usam o mesmo adaptador. A leitura restrita ao servidor qa_s28h_price_review_evidence e a decisão autenticada s28_decide_price_finding usam a mesma evidência. O painel precisa corresponder ao produto, MMV, MY, run, observação, fonte, fingerprint da evidência, quantia, moeda e período. A data de incorporação da prova válida atualiza a ordenação sem alterar a criação ou o fingerprint do finding. A proposta original da SX conserva startsOn nulo. O período é obtido da prova de 22/12.

| Produto | Finding | Preço de tabela | Situação antes da decisão |
| --- | --- | --- | --- |
| 1234 EX | faac591b-bc55-4367-a435-fd5315cbe705 | R$ 194.990,00 | Número JSON, confiança ausente |
| 1233 SX Prestige | 38d9fe12-b9bb-45ef-a897-970ec83cb349 | R$ 219.990,00 | Criado em 12/12, quarta posição por criação entre preços sem voto, confiança original de 93% |

Em Revisões, filtrar Preços e Kia Niro, abrir cada versão e conferir [a fonte](https://www.kia.com.br/niro) e a vigência de 04/12/2026 a 04/01/2027. O bônus de R$ 20.000,00 é informativo. Só o operador decide se deve usar **Aprovar e publicar preço**. Aceitar grava a referência da fonte, o período, a identidade e o operador autenticado e chama a função de publicação auditada. A revisão é inserida na mesma transação. Uma rejeição não publica. A repetição com a revisão antiga é recusada.

O teste [SQL isolado](../../scripts/staging/s28h-price-review-rollback.sql) executa cópias das funções com tabelas temporárias, identidade sintética e auditoria local. A prova depende da vigência atual dos dois casos. Não testa uma sessão autenticada real. A captura usa o componente Web renderizado localmente com dados de QA e sem envio de formulários.
