# Sprint 27 — Leapmotor B10 Configurador: piloto de leitura (QA)

**Estado em 2026-12-03:** adaptador de fonte implementado, testes determinísticos aprovados no Railway, sondagem HTTP real **não concluiu a validação de versão**. Nenhum item foi inserido na fila e nenhum valor canônico foi alterado.

## Fonte
- Página oficial: https://www.leapmotor.com.br/b10/monte.html
- O seletor exibe **B10 Elétrico (BEV)** e **B10 Ultra-Híbrido (REEV)**.
- O texto renderizado mostra cerca de dezenas de itens de série (ADAS, infotainment, bancos, conforto, autonomia de recarga, segurança).
- **A versão ativa padrão da página é BEV**. Isso não comprova equipamentos da REEV.
- O Brand Connector já descobriu e registrou o configurador como `CONFIGURATOR` em evidências, sem aprovar a seleção da versão.

## Implementação

1. `scripts/agents/leapmotor-configurator-equipment.ts` — leitura determinística de listas HTML de equipamentos; valida HTTPS/domínio, modelo, versão *selecionada*, seção de itens e limites de cobertura.
2. `scripts/agents/leapmotor-configurator-spec-job.ts` — entrada no **Spec Agent existente**, usando `classifySupervisedSpecClaims27` e aliases de escopo `GLOBAL` ou `LEAPMOTOR`; não cria novos agentes, specs, aliases nem valores em `product_specs`.
3. `scripts/agents/agent-job-worker.ts` — `input.leapmotorConfiguratorSpec={productId,url,probeOnly?}`; execução determinística, sem OpenAI e com erro seguro se a versão ativa divergir.
4. `scripts/agents/test/leapmotor-configurator-equipment.test.ts` — seleção BEV/REEV, URLs inválidas, lista insuficiente e extração; testes passaram na build Railway pinada a `298d580c` e `7206ea12`.

## QA real

- Primeiro probe em B10 EV MY2027 (`productId=1216`) recusado por `SPEC_CONFIG_PRODUCT_INVALID`: esse produto ainda não possui MMV canônico associado. A operação de sondagem foi ajustada para permitir pré-leitura **somente sem escrita**.
- Segundo probe `d22fe6e4-a298-4628-8ddb-f57c642f11ce`, mesmo produto, **FAILED** com `SPEC_CONFIG_SELECTED_VERSION_MISSING`.
- Essa falha prova que o HTML obtido por `fetch` no worker não forneceu a marcação de versão ativa esperada no extrator. Pode haver conteúdo gerado por JavaScript ou mudança de estrutura; **não foi comprovado qual** sem inspecionar uma captura renderizada.
- O worker recusou publicar findings quando não identificou a versão. Essa proteção é correta, pois não permite associar por engano a lista BEV ao Ultra-Híbrido.
- Nenhum consumo OpenAI e nenhuma mutação em `product_specs`.

## Para fechar o suporte a configuradores dinâmicos

- Capturar DOM renderizado após seleção explícita do modelo/versão por uma integração de navegador controlado no worker (ou extrair uma API de equipamentos oficial e estável, se verificável).
- Exigir vínculo demonstrável entre lista apresentada, versão comercial e MY. Não inferir versão a partir dos dois tiles do seletor.
- Guardar URL, versão escolhida, timestamp, hash da resposta renderizada e evidência pontual de cada item.
- Reconciliação de aliases globais no classificador existente; somente casos novos/ambíguos na fila de Revisões; evitar duplicações com catálogo PDF já registrado.
- Testes de ponta a ponta para BEV, REEV, falha de seleção, mudanças dinâmicas, listas vazias e falhas de rede, **antes** de habilitar publicação de findings do configurador em produção.

## Fora do escopo
Manutenção administrativa completa do catálogo canônico de specs — backlog independente `BACKLOG_SPEC_CATALOG_MAINTENANCE_AFTER_S31.md`. Não bloquear a Sprint 28 por essa tela.
