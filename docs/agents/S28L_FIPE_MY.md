# 28L · Expansão de anos-modelo pela FIPE em QA

## Decisão

O filtro anterior removia apenas o MY exato já associado. Cada referência mais antiga permanecia candidata mesmo depois de criar um ano mais novo. O staging, a seleção do Planner, a revisão e a aplicação agora consultam o maior MY do MMV. A comparação inclui todas as associações e todos os produtos vinculados, independentemente de atividade ou publicação.

Um produto sem vínculo só participa do máximo quando marca, modelo e versão completos correspondem a um único MMV brasileiro. A normalização admite caixa, espaços e o alias VW/Volkswagen. Nomes parciais, motorizações diferentes e versões especiais não são equivalências. A leitura não vincula nem reativa o produto histórico.

- Abaixo do máximo, a cotação fica no histórico. Candidatos antigos continuam preservados, sem voto sintético e sem avanço.
- Um par já materializado é reutilizado sem gravações. Conflitos de identidade não autorizam criação automática.
- Acima do máximo, permanecem as verificações de fonte, identidade, política e concorrência. O fluxo determinístico consulta novamente o catálogo sob o bloqueio do MMV. Um produto novo nasce ativo e privado. Spec e Price seguem elegíveis de forma independente pelo Planner existente.
- Sem MY, o maior ano comprovado em todo o histórico confirmado determina a primeira criação. O código de zero quilômetro 32000 fica fora da seleção.

## Monitoramento

O Planner reutiliza a janela FIPE do Flight Control. Um código confirmado unívoco, sem revisão impeditiva e com caminho único já comprovado pelo provedor para um MY cadastrado, permite consultar a lista de anos. O worker consulta detalhes apenas para anos superiores ao máximo e valida código, fabricante, versão FIPE, ano, valor e referência. O mesmo limite de requisições e o backoff do agente continuam valendo. Sem caminho seguro, a descoberta não presume a identidade de outra versão.

## Recibo de QA em 23/12/2026

Compass Blackhawk, código 017106-9, MMV 1c1ab753-6d5e-4268-b34b-2370fa760629. O produto 1240 e a associação 2027 ficaram intactos. Há cotações 2026 e 2027, zero produtos anteriores vinculados e zero findings de criação 2026. O candidato 2026 originalmente pendente continua no histórico. Os produtos sem vínculo rotulados Blackhawk 2.0 TGDI AT não foram fundidos com Hurricane Flex.

A simulação do Planner devolveu RECENT_EVIDENCE para a janela já consultada e WOULD_MATERIALIZE ao simular a próxima. A revisão 694 permaneceu SUPERVISED e as 16 reservas UNKNOWN foram preservadas. Não houve disparo manual nem criação real do MY2028.

[Regressão SQL](../../scripts/agents/test/s28l-fipe-forward-rollback.sql) com rollback e tabelas temporárias. Exercita seleção e gravações isoladas, substituindo a janela e a conclusão externa do job. Passaram os cenários 2026/2027/2028, primeira carga de três anos, histórico com e sem vínculo, versão distinta e repetição. O teste de transporte e descoberta FIPE passou em 26 casos. O typecheck e o build passaram. Lint e testes globais falharam no core, com 13 testes falhando também antes da alteração. Há divergências de formatação no repositório.

Worker QA 088debb9, deployment 53980918-feb1-4e33-bddd-96e0a8a19144. Migrations 20261223201139_qa_s28l_forward_model_year e 20261223201355_qa_s28l_confirmed_fipe_windows.
