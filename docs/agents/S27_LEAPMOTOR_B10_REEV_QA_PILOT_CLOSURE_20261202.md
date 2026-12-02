# S27 — Leapmotor B10 Ultra-Híbrido REEV MY2027: fechamento do piloto em QA

Data: 2026-12-02. Escopo **review-only**. Produto `products.id=1237`, MMV `3c69265e-176d-4e2e-bab7-2bb026c6eadf`. Este documento é um diagnóstico de QA, **não** uma aprovação de aliases, FIPE nem `product_specs`.

## Última execução observada

- Job/run: `88481913-b40c-431d-a83c-1111195d39c4` — `COMPLETED`.
- 40 observações devolvidas, 32 com excertos verificáveis (80% das extraídas); 8 rejeitadas: 4 `IDENTITY_METADATA`, 4 `UNVERIFIED_EXCERPT`.
- 32 findings em `agent_findings`, todos destinados à revisão; 0 aliases aprovados automaticamente.
- Telemetria da chamada por `agent_ai_usage_events.job_id`: modelo `gpt-5.4-mini-2026-03-17`, 4.196 tokens de entrada, 1.801 de saída, custo estimado **US$ 0,008487**.
- `product_specs` para 1237: **0 registros** antes/depois.
- Orçamento `qa:BR:LEAPMOTOR:SPEC_INTELLIGENCE`: cap US$ 2, consumo/reserva contabilizada US$ 0,090918 após o job (soma de diversas tentativas históricas).
- Railway QA `agent-worker`: commit `225d622876e49e3d003b288ea99e0be234428b95`, deployment `1f0871ba-147b-4f6c-afc7-5e074853d437` SUCCESS, com Vitest críticos + typecheck como build gate.
- FIPE identificou `305004-1` / `B10 1.5 16V` MY2027, confiança 0,76, mas candidate `05cb2814-1433-4d71-bd5c-5d4d29a1a7aa` permanece `PENDING`.

## Candidatos canônicos preexistentes — **somente revisão**

A inspeção em QA confirmou estes IDs do catálogo. Corresponder rótulos e unidades na Revisões não equivale a provar automaticamente o valor canônico:

| Rótulo da extração | Valor-fonte | Spec existente | ID catálogo | Decisão |
| --- | --- | --- | --- | --- |
| battery capacity | 18,8 kWh | `PW_0028` | 39 | Revisar vinculação e metodologia |
| electric motor power | 218 cv | `PW_0025` | 882 | Revisar: motor **traseiro** |
| electric motor torque | 240 Nm | `PW_0026` | 883 | Revisar unidade de exibição kgfm vs coluna Nm |
| cargo volume | 350 litros | `DM_0006` | 6 | Revisar unidade L |
| cargo volume with seats folded | 1.419 litros | `DM_0007` | 724 | Revisar unidade L e configuração |
| fuel tank capacity | 50 litros | `OW_0006` | 60 | Revisar unidade L |

Não criar nenhum desses seis specs como se fossem inéditos.

## Evidências que exigem atenção semântica

- `rear airbags count` / `sete airbags`: o trecho descreve **sete airbags no total**, não sete traseiros. **Não aprovar associação literal ao campo indicado pelo modelo.**
- `engine displacement` / `1.5 16V`: designação comercial de motor, não medição de cilindrada em cm³. **Não gravar como valor numérico de cilindrada.**
- `launch market availability` é disponibilidade comercial, **não equipamento**.
- `service interval` com meses **ou** distância precisa de decomposição; não gravar como um campo numérico simples.
- `panoramic sunroof area` e `wheelbase` usam `mais de`: preservar operador de desigualdade, sem reduzir a igualdade.
- `battery fast-charge time` depende de janela 30–80%; não mapear a tempo de recarga genérico.
- `suspension layout`, `air conditioning type`, `battery chemistry` não devem virar um simples booleano sem prova do conceito/valor.

## Critério de fechamento

**Piloto técnico de descoberta e revisão: concluído, com cobertura parcial.** Fonte oficial, extração, filtro de metadados, journal de evidências, telemetria e preservação canônica comprovados. Isto **não** significa que os specs foram importados, que a FIPE foi aprovada ou que o pipeline multiagente esteja liberado.

**Pendências de produto/QA:** revisão do match FIPE, desambiguação e aprovação canônica separada, política de valores parciais, revisão da cobertura das quatro citações rejeitadas. Não elevar a modo semi-autônomo até benchmarks GWM/Ford/B10 e CI geral.

Referências internas: `agent_runs.id=88481913-b40c-431d-a83c-1111195d39c4`, `agent_ai_usage_events.job_id=88481913-b40c-431d-a83c-1111195d39c4`, `agent_findings.run_id=88481913-b40c-431d-a83c-1111195d39c4`.
