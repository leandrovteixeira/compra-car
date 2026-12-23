# 28K · FIPE e ano-modelo em QA

[Atualização do piloto com Specs e Price](S28K_MULTI_SOURCE.md)

Em 23/12/2026, a aprovação FIPE já gravava DEPENDENCY_READY e candidatos. O Planner não consumia o evento e a elegibilidade FIPE_MY_PENDING impedia o caminho de reutilização. A migração 20261223143625_qa_s28k_fipe_my integra a leitura ao claim existente antes do checkpoint e da avaliação de produtos.

A cada ciclo livre, o Planner trata até um candidato em transação, sob o lock existente. Confere política, agenda, trabalhos ativos, intervalo após falha, revisão de identidade, código confirmado único, fabricante, rótulo exato de modelo e versão, ano, mês, valor e URL no histórico. Um nó existente requer evento correspondente. Candidatos sem nó podem ser recuperados pelo histórico. Abreviações divergentes, decisões humanas, conflitos de produto e propostas de MY sob revisão ficam fora da aplicação automática. O preço de avaliação FIPE serve apenas para conferir a referência.

O job, a execução, o finding com evidência, o ano ativo, o produto privado e o recibo CANONICAL_APPLIED são gravados juntos. Nenhum voto é emitido. A decisão técnica usa reviewed_by nulo. O Planner reavalia Spec e Price no mesmo ciclo ao detectar o produto novo. A ausência de MY na FIPE permite reutilizar evidência oficial pelo fluxo existente, inclusive quando o vínculo aceito ainda aparece como FIPE_MAPPING_PENDING. O checkpoint considera eventos de prontidão.

## Recibos reais

| Versão | FIPE | Job | Produto | Hora de Brasília |
| --- | --- | --- | --- | --- |
| Arcfox T1 PRO | 310001-4 | dfc7888e-8cd4-4dba-9062-4042b8882ef4 | 1296 | 11:36:30 |
| Arcfox T1 MAX | 310002-2 | d907bf41-21bf-4b98-a315-8182ea0b41d0 | 1297 | 11:36:37 |

Ambos com referência 12/2026, MY 2027, fabricação desconhecida, dependência APPLIED e custo zero. Spec aguarda fonte aplicável (SPEC_SOURCE_NOT_APPLICABLE). Price informa PRICE_COMPACT_PERMIT_REQUIRED. A página da marca sem ano não foi usada para publicar preço nem especificações.

O Arcfox T5 MAX já tinha o job f3b51e05-283f-4be1-91e5-379650f8bd5e e o finding PRODUCT_YEAR_UNCERTAIN 25cb18a1-ee89-45e2-b0b9-1288ba26781f. A [fonte oficial](https://www.baicauto.com.br/veiculos/arcfox-t5) no snapshot de QA mostra preço sem MY. A reavaliação encontrou a mesma versão de evidência. Nenhum job duplicado ou produto criado.

A revisão 694 permanece SUPERVISED com BAIC, Kia, Jeep e Volkswagen ligadas, frequência 4 vezes ao dia e 16 reservas UNKNOWN. O worker 649e0e17 consumiu a alteração sem troca do binário.

## Validação

O ensaio scripts/agents/test/s28k-fipe-my-rollback.sql usa a fotografia de QA de 23/12. Executado antes e depois da publicação, cobre o switch de MY, três ciclos, deduplicação, evidência T5, ausência de votos e reservas e reavaliação dos dois destinos. O ensaio prévio usa transação revertida e pode consumir números de sequência.

Passaram 21 testes focados em MY e semântica de fontes, typecheck e build. A verificação global anterior à alteração dos arquivos registrou 13 falhas em 1.628 testes de core, 8 erros de lint e 1.126 arquivos fora da formatação.
