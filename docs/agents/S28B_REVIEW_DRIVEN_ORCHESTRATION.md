# Sprint 28B — replanejamento após revisão humana

## Resultado real em 12/12/2026

O operador aprovou os dois findings na UX. Nenhuma ferramenta do agente enviou
ACCEPT/REJECT/DEFER para findings reais. A decisão e a aplicação ocorreram pela
função atômica existente s26_decide_model_year.

| Finding | Decisão humana (Brasília) | MY canônico | Produto |
| --- | --- | --- | --- |
| e3555365-2fa9-4f25-b66c-4e5597ae7976 — Blackhawk | ACCEPT 17:14:20 | 5c6b50e3-9a4b-478f-bc69-51e7d62b50fa — 2027 | 1240 |
| 8394ac09-1c57-4726-a1e6-9fb66a724a66 — Série S MHEV | ACCEPT 17:14:27 | 1c36d8e6-f533-4d11-b563-743856f926a7 — 2027 | 1241 |

O Worker existente detectou os recibos ainda não processados no seu loop de
claim e persistiu reviewReceipt/downstream nos dois jobs originais. Não houve
reenvio de aprovação, reaplicação de MY ou chamada manual de replanejamento real.
As aprovações antecederam a migração do gancho; a detecção de recibos cobriu
essa janela. A ligação direta na aplicação cobre decisões futuras.

Foram produzidas quatro reavaliações: duas Price elegíveis de negócio, ainda
PRICE_COMPACT_PERMIT_REQUIRED; duas Spec bloqueadas SPEC_SOURCE_NOT_APPLICABLE.
Materialização/execução downstream: **zero**. Política preexistente 71 continua
DISABLED/paused e o escopo financeiro Price vigente só admite o lote Kia anterior.
Não se afirma E2E até execução de Price/Spec. Nenhum novo job ou finding neste ciclo.

Cobertura: 6 → 8 MMVs com MY canônico, em 20 ativos (30% → 40%); oito vínculos MY.
Produtos ativos: 194 → 196. Os dois Jeep foram efetivamente enriquecidos.

## Decisão arquitetural: reutilizar aplicação, planner e claim existentes

Não há nova fila, novo orquestrador, tabela financeira ou switch. A aplicação
canônica existente chama qa_s28b_reassess_completed_job após persistir o produto.
O loop claim_next_agent_job detecta somente recibos de revisão ainda não vistos,
inclusive rejeição e adiamento, e usa a mesma reavaliação. Um recibo processado
não repete pesquisa nem decisão. A reavaliação não altera modo, pausa, switches,
Budget Control ou Gate; jobs elegíveis só usam qa_s28b_materialize_work no modo
SUPERVISED autorizado, com as permissões/admissões já exigidas por esse contrato.

Revisão duplicada devolve o recibo canônico sem atualizar timestamps, duplicar
produto ou alterar evidência de dependências. Rejeição não aplica MY e mantém
UPSTREAM_REVIEW_REJECTED; adiamento mantém UPSTREAM_REVIEW_POSTPONED.

O plano é restrito ao MMV e MY da decisão. Revisões de outro MY não bloqueiam
Price/Spec de um ano já aprovado; bloqueios de identidade permanecem por MMV.
Uma exceção de replanejamento fica registrada de forma segura e não interrompe
o claim de trabalhos independentes. Durante a publicação foi corrigida uma
referência SQL ambígua (42702); o teste passou a reproduzir a role do Worker.

Migrações QA efetivas: 20261212201518, 20261212201717 e 20261212201910.

## Ford: lacunas identificadas

- Ranger XL CH MT, finding 46577c3d-f866-4759-964f-8e06379b5af7, e CH AT,
  af6588c3-0a6e-46db-ac8a-fe72349ec408: as fontes confirmam as versões, mas
  não ligam explicitamente um MY a cada identidade. O conector Ford já possui
  índice comercial, configurador e ficha técnica. A ficha revisitada lista
  colunas XL CH MT/AT, porém o texto da página PDF não declara MY; ano em URL
  ou título/metadata não é aceito como prova da aplicabilidade a essas versões.
- Raptor, finding 60902bd1-05f2-4f3e-91a8-d4a9ba0eec01: a página oficial tem
  2026 no cabeçalho comercial, mas o candidato MMV armazenado é de nível MODEL,
  sem versão/MY estruturados. O título do documento ainda menciona 2024. Não se
  converte esse conflito em MY canônico por extrapolação do nome da versão.

Fontes do conector foram reutilizadas para a análise sem geração paga:
[Raptor](https://www.ford.com.br/picapes/ranger-raptor/raptor-4wd-at/),
[índice comercial](https://www.ford.com.br/todos-os-veiculos/comerciais/),
[ficha Ranger](https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2025/nova-geracao-ranger/update-images/pdf/fbr-nova-ford-ranger-ficha-tecnica.pdf).

Os três findings seguem PRODUCT_YEAR_UNCERTAIN, sem proposta e sem nova decisão.
Os contratos retornam DEPENDENCY_OR_REVIEW_BLOCKED e não os reenfileiram sobre
a mesma evidência. Pesquisa complementar Brand/MMV continua pendente de envelope
e admissão válidos; não se criou job pago para substituir a prova ausente.

## Validação e limites operacionais

Teste SQL em rollback usa exclusivamente findings sintéticos, sem decidir os
cinco reais. Passou para ACCEPT atômico + replanejamento, REJECT sem aplicação,
duplicidade sem novo timestamp/produto/job, isolamento de MY e preservação do
job de outra identidade. O pós-teste real read-only comprova as duas decisões
humanas, MY/produtos, recibos detectados pelo Worker e propostas downstream.

Typecheck global: nove tarefas passaram. Build passou. Lint executado: oito
erros da base. Suíte global executada: 1576 passes e 13 falhas (dez conhecidas e
três timeouts no módulo comercial, sem mudanças TypeScript neste ciclo).
Format:check executado: 436 arquivos da base apontados. Advisors de segurança
sem novos alertas; claim validado também com service_role. Testes sintéticos
e pós-teste real passaram, sem decisões de teste persistidas.

Execução independente real neste ciclo: não demonstrada. Não havia modo ativo
nem admissão financeira Price Jeep; Spec não tem fonte aplicável. A revisão
pendente não criou pausa global: a política 71 e seus limites não foram alterados.
Continuidade até novos jobs permanece **PENDENTE**, sem contornar os gates.

Custo novo de IA e reservas novas: zero. UNKNOWN Price preservadas em US$0,009131,
sem custo individual atribuído. Saldo conservador global: US$0,990869/dia e
US$9,990869/mês. Limites mantidos em US$10/mês, US$1/dia, US$0,50/dia/agente,
uma vaga global e uma por marca. EX sem reenvio; SX/finding preservados.

Mudanças instaladas somente no Supabase QA; Worker 05570790…/8187c8dc e Web
153bc73e…/6c64ee3d mantidos. Produção e Legacy não foram alterados.
