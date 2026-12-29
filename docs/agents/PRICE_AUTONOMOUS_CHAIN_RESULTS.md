# Price Autonomous Chain — recibo QA

28/12/2026, 22:02 BRT. Escopo aplicado somente ao projeto QA
`shfsjyjxmgwnlexmdkcs`. Railway QA `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`;
o ambiente desse projeto tem nome interno `production`, não é o projeto de
Production. Nenhuma mudança de configuração/deploy Web ou Worker foi necessária.
O Worker existente consumiu o caminho Flight atualizado pelas migrations.

## Execução real, sem job SQL manual

| Campo | Recibo |
| --- | --- |
| Produto | 1173 — GWM Ora 5 BEV58 MY2027 |
| MMV | `5295d751-b3a7-49f8-9f7b-e0a019bddf34` |
| Job automático | `58390d99-d1f5-4600-956b-7c2afb223200` |
| Run | `9f926a12-3e69-467b-b856-d281c2b7c147` |
| Worker deployment existente | `cbac3619-e58f-45b7-8cd5-60af32063785` |
| Criado/claimed | 2026-12-29 01:02:43.329183 UTC |
| Concluído | 2026-12-29 01:02:51.859399 UTC |
| Provider/modelo | flight-paid / gpt-4.1-mini-2025-04-14 |
| Reserva máxima | USD 0,002174 |
| Reservation | `0b080eca-d74c-42f6-8f05-5566a217bc06` |
| Admission | evento 13, ADMITTED |
| Gate | exatamente um ALLOWED, política 696 |
| Usage | 330 input, 4 output, 0 cached, 334 total |
| Custo reconciliado | USD 0,000139, PROVIDER_USAGE, reservation COMPLETED |
| Resultado | BLOCKED_SOURCE / PRICE_NOT_FOUND_IN_OFFICIAL_EVIDENCE |

O custo é calculado pelo Flight com o usage medido retornado pelo provider;
não é uma verificação independente da fatura. HTTP 200 e USAGE_CONFIRMED no
Worker. Claim com poll de 5400 ms; conclusão em cerca de 8,5 segundos incluindo
preflight e chamada. Sem permit de produto/lote e sem intervenção de operador.

A captura oficial `cae671e0-c47b-4385-ac32-591cd9615f12`, URL
`https://www.gwmmotors.com.br/pt/modelos/ora5`, contém somente trecho sobre
multimídia no documento semântico disponível. O resultado significa ausência
de preço **nessa evidência capturada**, não prova de ausência em toda a web.
Nenhum finding foi criado por esse run; nenhum MSRP foi publicado. O finding
antigo de 01/11/2026 continua arquivado/inativo, sem alteração.

Depois de vários polls e das correções de continuidade, permaneceu exatamente
um job para a evidência `ce79d04cfbb0d88651b4f5f9a8d340e4`. Mudanças de
timestamp/ID de captura não reabrem gasto. Novas fontes, conteúdo semântico,
readiness ou janelas elegíveis acordam a reavaliação; conteúdo igual enviado
continua suprimido. BLOCKED_BUDGET tem retry automático de um minuto.

## Validação

- Regressão SQL em QA com BEGIN/ROLLBACK, aprovada com as quatro migrations:
  Ora 5 pronto sem preço, custo/payload limitados, nenhuma permissão manual,
  orçamento diário e cap próprio do agente insuficientes persistidos como
  BLOCKED_BUDGET, UNKNOWN incluído na exposição, slot único
  disputado pelos cinco brands, quatro janelas de seis horas, repetição
  suprimida, nova evidência reabre, preço confirmado não duplica, oferta
  promocional com condições, ambiguidade e validade expirada rejeitadas.
- Fixture de nova evidência oficial exata gerou finding para revisão por caminho
  determinístico sem provider. Uma segunda avaliação não duplicou o finding.
  Tudo revertido: não é evidência de uma oferta real nova da fabricante.
- Worker/adapter: 34 testes em 3 arquivos; recibos/SQLSTATE 57014: 5 em 2;
  Gate e execução limitada: 19 em 3. Total: 58 testes focados aprovados.
- Typecheck e build gerais aprovados.
- Lint geral falhou em 7 erros preexistentes de core. Test geral falhou em
  11 testes de core, com 1643 aprovados. Format geral aponta 404 arquivos.
  Nenhum arquivo de core foi modificado por esta entrega; suíte geral não verde.
- Checks críticos Supabase de segurança, desempenho e saúde sem issues.
- Rollback testado dentro de transação revertida: restaurou
  PRICE_COMPACT_PERMIT_REQUIRED, mantendo a recuperação ativa após ROLLBACK.
- Polls após ajuste: amostra de 12 entre 4065 e 4377 ms, sem 57014 observado.
  A cobertura automatizada verifica diagnóstico seguro de timeout; a amostra
  não garante ausência futura de timeout sob outras cargas.

## Preservação e operação

Policy 696 antes/depois: checksum `de17754455b34d9d036713fbc6553e49`.
SUPERVISED, cinco brands ON, Ford OFF, autoRun e 4/dia preservados; Gate,
USD 0,10/dia, USD 10/mês, budget do agente e concorrência global 1 intactos.
Catálogo: 376 produtos antes/depois. Arquivo: 1925 entradas na conferência final,
sem alterações de arquivo por esta entrega. Histórico financeiro e UNKNOWN
preservados; somente novos recibos reais foram acrescentados.

Planner Price: PRICE_AUTOMATIC_INVESTIGATION; Spec do mesmo produto permanece
SPEC_SOURCE_NOT_APPLICABLE. As dependências de Spec não bloqueiam Price.

Migrations QA: `20261229010238`, `20261229010542`, `20261229010751`,
`20261229011239`. A última torna explícita a negação do cap próprio do agente
no preflight e na revalidação de reserva/Gate, sem alterar cap algum.
Filenames locais alinhados às versões atribuídas pelo serviço de migrations.
Decisão: `PRICE_AUTONOMOUS_CHAIN_ADR.md`. Rollback:
`scripts/staging/price-autonomous-chain-rollback.sql`, aguardando settlement de
jobs em execução. Mantém estado, jobs, runs e histórico financeiro para auditoria.

Limitações: o caminho pago analisa capturas oficiais existentes, sem ferramentas
de busca irrestritas. A confirmação de um preço real depende de evidência exata
de versão/MY e condições comerciais. Não foi publicada oferta real para testar
o cenário positivo. Não se aguardou um ciclo completo de 24 horas: as quatro
janelas foram verificadas pela função de calendário e pela política preservada.
Os cinco brands foram testados como concorrentes pelo slot único, sem executar
cinco chamadas pagas simultâneas. Production e Legacy intocados.
