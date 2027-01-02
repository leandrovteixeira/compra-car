# M4.2B.1 - Railway release certification

Escopo posterior revisado pelo responsavel: [certificacao inerte de artefatos e rollback concluida](PLANNER_V2_M42B1_ARTIFACT_QA.md). Este documento preserva o bloqueio do pedido anterior de reproduzir o laboratorio funcional no Railway.

**NO-GO no preflight de isolamento; interrompido antes de criar recursos.** A estrategia Git + Dockerfile esta aprovada, mas a homologacao dos cinco novos artefatos nao foi executada. Nenhum SHA de release ou build/deployment ID novo para apresentar. [Recibo somente leitura](receipts/planner-v2-m42b1-isolation-preflight.json).

## Gate que interrompeu a execucao

A instrucao desta etapa exige ambiente sem conexoes operacionais com QA, Production ou provedores pagos, e interrupcao antes de criar recursos caso falte capacidade de isolamento. Ainda nao existe um envelope Railway comprovado para executar o harness certificado nessas condicoes.

Railway documenta separacao da rede privada entre projetos e ambientes. Isso permite separar a comunicacao interna, mas nao comprova bloqueio dos endpoints publicos operacionais. [Rede privada](https://docs.railway.com/networking/private-networking/how-it-works). A documentacao de saida mantem IPv4 quando IPv6 esta desabilitado; desabilitar IPv6 nao e isolamento de egress. [Outbound networking](https://docs.railway.com/networking/outbound-networking).

Contratos consultados antes de qualquer criacao:

- `create_project`: projeto/ambiente novos, sem argumento de politica de saida.
- `create_service` e `update_service`: configuracao/build/CMD/crons/replicas e IPv6, sem controle de bloqueio de saida no contrato exposto.
- Railway CLI 5.26.0, `outbound-network --help`: status, static-ip, ipv6. Nao foi encontrado um controle deny/allowlist na interface consultada.
- Schema `create_sandbox`: nao foi invocado; um sandbox com servicos pode derivar repositorios, variaveis e volumes do ambiente. Nao foi tratado como substituto certificado do isolamento exigido.

**Nao se afirma que o Railway ou Hobby sejam incapazes de isolamento.** O fato observado e mais restrito: os controles consultados e o harness existente nao oferecem uma configuracao ja certificada que permita iniciar estes ensaios sem risco de conexao operacional. Nao houve rejeicao de permissao nem teste de criacao para descobrir permissao. Ausencia de tokens reais e protecao necessaria, mas nao substitui impedir conexoes indevidas.

## Por que o ensaio local nao pode ser declarado portavel

O [harness nativo](../../scripts/agents/planner-v2-m42a4-native-runtime.ts) cria explicitamente rede Docker `--internal` (linha 163), aliases e bind mounts. Essa rede era parte da barreira de isolamento; nao era apenas organizacao de nomes.

O [preload de transporte](../../scripts/agents/test/fixtures/planner-v2-m42a4-isolated-fetch.mjs) redireciona fetch/transportes selecionados para mocks e exige `http://rest:3000`. Ele nao e uma politica de rede para todos os sockets, processos e ferramentas. O [ensaio Web](../../scripts/agents/planner-v2-m42a4-web-certification.ts) tambem depende de aliases, gateway e certificado TLS montado. Transplantar variaveis ou trocar apenas o Dockerfile nao demonstra o mesmo isolamento no Railway.

Nao houve tentativa de conectar a endpoints QA, Production ou provedores para testar essa lacuna. Nao foram copiados tokens, banco, volumes ou variaveis operacionais. O inventario de projetos foi lido; nenhum servico de Production foi consultado ou alterado.

## Matriz de aceite

| Fronteira | Resultado | Evidencia / pendencia |
| --- | --- | --- |
| Leitura Railway autenticada | PASS limitado | Inventario de projetos e QA retornados; nao prova direito de criar recursos |
| Preservacao dos cinco servicos QA | PASS da leitura | Mesmos deployment IDs/fontes, uma replica, crons Scheduler/Consumer */5; sem staged changes |
| Isolamento de runtime e mocks | NO-GO | Equivalente ao envelope local ainda nao certificado |
| Release Git congelada / Dockerfiles novos | NAO EXECUTADO | Interrompido no gate anterior; sem push em qualquer branch |
| Cinco builds Railway / runtime / CMD | BLOQUEADO | Nenhum recurso, build ou deployment novo |
| Nove contratos, Web, Watcher e roles | BLOQUEADO | Nao reaproveitar PASS local como prova Railway |
| Ciclo CAS/drain/settlement/fencing | BLOQUEADO | Nenhuma transicao realizada |
| Rollback real V1/5 sem inicio obsoleto | BLOQUEADO | Nao ensaiado com artefatos Railway |
| Custo adicional / limpeza | SEM RECURSOS | Zero provisionamento nesta tentativa; nenhuma fatura consultada; nada temporario a desligar |
| Preflight M4.2B | NO-GO | Nao reapresentado como pronto para corte |

## Recuperacao necessaria antes de criar recursos

Definir e comprovar um envelope de ensaio que permita somente o banco/Auth/PostgREST/mocks descartaveis, sem credenciais, referencias ou conexoes operacionais. Isso pode usar um mecanismo de rede efetivamente suportado ou outra barreira equivalente demonstrada; nao presumir que projeto novo, IPv6 OFF, preload parcial ou sandbox herdado sejam suficientes.

O envelope precisa cobrir Web e seus subprocessos, Worker, Scheduler, Consumer, AI OFF e ferramentas de teste, com testes negativos de caminhos de saida e positivos para servicos locais. Adaptar endpoints/aliases/TLS e carregamento do preload sem alterar as validacoes de integridade dos agentes. Provar a barreira antes de qualquer criacao/push que possa disparar deploy. A estrategia de cinco Dockerfiles, branch isolada, identidade rastreavel e rollback permanece a [ja aprovada](PLANNER_V2_M42B_ALTERNATIVE_RELEASE_STRATEGY.md); esta lacuna nao e resolvida mudando registry ou plano.

Somente apos esse gate, construir os cinco artefatos e executar a matriz completa desta etapa. Rollback deve ter pins V1/5 antes de inicio, nunca restauracao V1/1 seguida de edicao. Nenhum build ou certificacao operacional foi simulado como executado para encerrar o bloqueio.

## Preservacao e validacao

QA permanece sem alteracoes desta tentativa. Sua leitura de servicos confirma ausencia de staged changes; V1/1, politica 701 e financeiro referenciam a [ultima baseline SQL](receipts/planner-v2-m42b0-qa-readonly.json), sem alegar nova auditoria de banco. Zero deploy, migration, CAS, DRAINING ou chamada paga. Production e Legacy intactos.

Somente recibo/documentacao alterados. JSON, links locais, formatacao dos novos arquivos e diff Git verificados. Suite de aplicacao e testes Railway nao executados, pois a instrucao de parada foi atingida antes de recursos ou mudancas de runtime. **M4.2B.1 incompleta; M4.2B continua NO-GO.**
