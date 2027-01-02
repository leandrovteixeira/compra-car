# M4.2B.1 - Railway Artifact & Rollback Certification

**PASS no escopo revisado: cinco artefatos construidos pelo Railway, identidade/configuracao verificadas e retorno V1/5 comprovado com diagnostico inerte. Nenhum cutover executado.** O bloqueio do [ensaio anterior](PLANNER_V2_M42B1_QA.md) nao foi contornado: o laboratorio funcional nao foi transplantado para o Railway. Esta entrega certifica distribuicao/configuracao; contratos funcionais e financeiros continuam nas evidencias separadas da [M4.2A.4](PLANNER_V2_M42A4_QA.md).

## Release congelada e isolamento

- Repositorio: `leandrovteixeira/compra-car`; branch nova `release/m42b1-inert-5047ff71`; SHA **5047ff71a5d11ce192853965895b2c7f0bb0de95**. As cinco fontes foram explicitamente fixadas nesse commit, sem seguir pushes. Nenhuma branch operacional recebeu push.
- Primeira revisao `a9cc2651...`: cinco builds concluidos, com uma falha inicial Scheduler/next/font e uma tentativa no mesmo SHA que passou. Revisao final apenas removeu o ENTRYPOINT fixo da imagem: o CMD operacional e preservado e o diagnostico e um start override dos servicos temporarios. Ambos os historicos foram retidos.
- Projeto temporario novo `d38d8b59-704c-4ca5-b1f0-7da671820744`; ambiente `artifact-certification`, `8fc36d6e-8c29-46a4-b929-5bd95f2dea4a`. Criado vazio, sem clone de ambientes, shared variables, volumes, bancos, dominios ou proxies publicos.
- Sete variaveis definidas: modo INERT_ONLY, authority, epoch, require-explicit, perfil esperado, caminho Dockerfile e AI legado OFF. Sem copiar variaveis, tokens, URLs ou segredos operacionais. Os fontes originais conservam suas referencias estaticas, mas nao sao importados/executados pelo diagnostico.
- Crons temporarios nulos, uma replica sfo, restart NEVER, overlap/draining 0, limite 0.5 GB/1 vCPU. Crons operacionais */5 do Scheduler/Consumer constam no manifest para futura instalacao; nao foram ativados ou testados como agendamento neste ensaio.

[Preparacao e baseline dos servicos](receipts/planner-v2-m42b1-artifact-preparation.json), [hashes dos blobs Git congelados](receipts/planner-v2-m42b1-local-source-hashes.json) e [receitas explicitas](../../ops/planner-v2/railway-certification/services.json).

## O que realmente foi executado

O start override e `node /app/ops/planner-v2/railway-certification/diagnostic.mjs <CMD original>`. Ele importa apenas modulos Node, valida perfil e ambiente antes de abrir um servidor HTTP de healthcheck, compara SHA com identidade gravada no build e confere os argumentos. Nao inicia Next, Worker, agentes, polling, wrappers operacionais, dispatch, send ou adaptadores. Nao faz requisicoes de saida. O campo `outboundConnectionsInitiated=0` e declaracao do processo auditado, nao medicao independente de firewall; bytes de rede da plataforma sao contabilizados separadamente.

Cada Dockerfile preserva base Node por digest, pnpm 10.34.5, instalacao frozen-lockfile, build Web e CMD/cwd do candidato correspondente. Exclusoes incluem Legacy, .git, .env*, node_modules/.next locais, logs e .local-reports; o build rejeita caminhos excluidos presentes. `RAILWAY_GIT_COMMIT_SHA` e obrigatorio para a identidade, sem fallback UNPINNED. Nenhuma migration e executada no Dockerfile ou pre-deploy.

Wrappers Web `s28c-flight-policy-startup.mjs` e Worker `s28-price-worker-startup.ts` permanecem nos fontes e seus hashes foram conferidos; nao foram executados. O bootstrap inline antigo do AI e comandos/branches atuais foram auditados nos [recibos anteriores de configuracao](receipts/planner-v2-m42b-git-build-readonly.json). Nao se declara compatibilidade operacional desses wrappers historicos com outro SHA: a futura configuracao QA precisa usar o bootstrap aprovado e comparar explicitamente os overrides, sem heranca silenciosa.

## Cinco artefatos finais rastreaveis

Todos emitiram Node **v22.24.0**, plataforma **linux/x64** (amd64), SHA final correto e CMD/cwd esperados. Trinta recibos de runtime da revisao final foram comparados com hashes dos blobs Git. Digests abaixo sao os publicados pelo builder Railway, correlacionados por snapshot de build e deployment; nao sao digests das imagens Docker locais e nao sao URIs GHCR.

| Servico | Primeiro deployment final V1/1 | Digest Railway verificado |
| --- | --- | --- |
| Web | a8c1b015-9f45-4ceb-b22c-47b59cd94e75 | sha256:fa8f36c968d3685cb7bfd3aa35b248d7d3ac44399679e5b9e82dcd2d3a0fed53 |
| Worker | be869549-6100-4cb0-8c84-7ac425006130 | sha256:918b84a0a76bba6ccedbb6eabd9300f0440da14d65b0e78b983639bd1274cb87 |
| Scheduler | d89d412e-0ecc-4a87-afbd-e5b49705379e | sha256:57f5f0f12ab85749d9ff43bbf69ac0d6a444845d4e391ba4b1ad156ba4e698db |
| Consumer | c3ff6407-5ba1-4c91-adc8-55bdc953a041 | sha256:7644a811ebce16d87a9ae26cad650b140ff95fc581eadc519a5f16b2952b6776 |
| AI Worker OFF | e9eb8277-0680-4fc7-8e08-d0297a72e5d0 | sha256:947ea2882e1e099519b1c4bb320b4b09b20fb9fdf0ac8db1f668b75351810afc |

[Recibo integral](receipts/planner-v2-m42b1-railway-artifacts.json): deployment IDs, snapshots de build, linhas de digest, configuracoes e variaveis por nome, perfis, horarios e restauracoes. Os IDs de snapshot e IDs retornados nos logs de build nao foram confundidos com IDs de deployment. Nao se exigiu igualdade entre builds independentes e imagens locais.

## Perfis e rollback de plataforma

Cada servico percorreu **V1/1 -> DRAINING/2 -> V2/3 -> DRAINING/4 -> V1/5**, com as tres variaveis de authority/epoch/perfil esperado escritas na mesma chamada antes do deployment. Sao perfis de configuracao de processos inertes: nao houve CAS nem autoridade de banco DRAINING/V2.

Depois de registrar um alvo valido V1/5, o ensaio colocou somente o perfil esperado em `ROLLBACK_PROBE`, mantendo authority V1/epoch 5. O diagnostico rejeitou a configuracao antes do listener, sem iniciar agente. Nao houve restauracao de um alvo V1/1 obsoleto.

**Achado operacional:** `redeploy(deploymentId anterior)` nao restaurou automaticamente variaveis. Nas tres primeiras tentativas, o valor invalido atual foi mantido e o diagnostico voltou a rejeitar. Isso foi registrado como experimento negativo, nao como rollback bem-sucedido. A documentacao distingue rollback nativo, que restaura variaveis, de redeploy; a mutation nativa de rollback nao foi exercitada aqui. [Acoes de deployment Railway](https://docs.railway.com/deployments/deployment-actions).

Procedimento que efetivamente passou nos cinco servicos:

1. Selecionar somente deployment cujo recibo comprova SHA congelado e V1/5; recusar alvo sem essa associacao.
2. Restaurar explicitamente authority=V1, epoch=5, require-explicit=true e expected-profile=V1/5 com **skipDeploys=true**.
3. Somente depois chamar redeploy do deployment verificado, reutilizando sua imagem.
4. Exigir novo recibo com V1/5 antes do listener, healthcheck SUCCESS e digest igual ao alvo. Nao corrigir epoch apos iniciar.

| Servico | Alvo verificado V1/5 | Deployment restaurado SUCCESS |
| --- | --- | --- |
| Web | 17450586-5ac7-41fa-8b42-b893fcb54449 | 9e96f725-5361-471f-a0ee-df18f2a5d600 |
| Worker | 3eba4647-47ea-4697-9da2-14601e0929bc | d6e565ed-c43c-4fc8-a7ca-6b48aae9119d |
| Scheduler | 5349462f-a48c-41f3-bbbf-14cca57b6d8e | 2470154d-5972-425b-a0b4-759eaa375c19 |
| Consumer | 99a178e3-00b6-481c-adca-d4ea70fe2397 | 738e6854-50f6-4e70-a528-074be174d1b8 |
| AI Worker | 95a24b94-6aea-45b0-b88f-96dcb99e7d1e | 9ea06f22-953e-451c-8dfd-507dcb0ec309 |

Cinco digests alvo/restauracao iguais; snapshots/deployment IDs novos foram registrados. Isso prova reutilizacao das imagens e pins antes do inicio no caminho exercitado, nao uma garantia universal contra qualquer escolha manual de alvo errado. A aplicacao operacional continua dependendo do fencing certificado separadamente.

## Custo e limpeza

Medicao de runtime de 02/01/2027 01:15 ate aproximadamente 01:34 UTC: **6.338611 CPU-segundos**, **219980437953 byte-segundos de RAM**, **79794 bytes de TX publico**. Aproximacao a preco de lista: **USD 0.000900**, com GB decimal e tarifas por minuto publicadas; nao e valor faturado, nem atribui TX a provedores. Builds gratuitos segundo a [tabela Railway](https://docs.railway.com/pricing/plans#resource-usage-pricing). Telemetria pode chegar com atraso; creditos/arredondamentos nao foram medidos.

Consulta de custo por workspace retornou `Usage queries are not enabled for this account`. CLI local retornou OAuth `invalid_grant`; nao houve renovacao ou mudanca de token. O conector permaneceu funcional para execucao e limpeza.

Os cinco servicos temporarios foram excluidos apos salvar recibos. Leitura final: **zero servicos, volumes, buckets, shared variables e staged changes**. Restou somente o projeto/ambiente vazio como metadado: exclusao de projeto nao esta exposta pelo conector, e o CLI local nao esta autenticado. Nao restou recurso faturavel ou processo temporario. [Metricas, limitacoes de faturamento e recibos de remocao](receipts/planner-v2-m42b1-cost-cleanup.json).

A limpeza removeu os servicos e seus triggers; os IDs acima sao evidencia historica, nao alvos atualmente disponiveis para acionar rollback em QA. As duas branches congeladas permanecem para rastreabilidade. Nao criar dependencias de corte em deployments temporarios ja removidos.

## Matriz GO/NO-GO e limites

| Item | Resultado |
| --- | --- |
| Cinco builds/deployments finais, fonte/pins e identidade | PASS |
| CMD, cwd, runtime e hashes dos arquivos | PASS |
| Ambiente inerte sem variaveis/conexoes operacionais | PASS no caminho auditado; nao certifica firewall de egress |
| Cinco perfis por servico e rollback explicito V1/5 | PASS |
| Falhas de configuracao rejeitadas antes do listener | PASS |
| Restauracao automatica de variaveis por redeploy | NAO SUPORTADA no ensaio; procedimento explicito certificado |
| Custos adicionais | Consumo medido; custo de lista aproximado; fatura por projeto indisponivel |
| Limpeza de recursos faturaveis | PASS; projeto vazio permanece como metadado |
| Execucao de agentes/contratos financeiros no Railway | FORA DO ESCOPO; nao declarada |
| Cutover QA | NAO EXECUTADO; preflight operacional ainda condicionado |

Lint e typecheck: nove tarefas PASS cada. Suite completa: **3981 PASS/19 skips historicos**; diagnostico: **3 PASS**. Build local PASS. Format global FAIL em **363 arquivos**: divida anterior de 362 mais o plano M4.2B.0 ja existente, sem alterar/desativar regra; novos arquivos do diagnostico e documentos desta entrega com formatacao verificada. Falha EPERM do runner Node em sandbox foi evitada executando o arquivo de teste diretamente, com resultado dos tres testes registrado.

Fontes Web via next/font continuam dependencia externa de build; uma falha transitoria foi observada e registrada. Rebuild futuro e novo artefato, sujeito a identidade e gates; nao presumir que um Git SHA basta. Os CMDs e wrappers nao foram operacionalmente iniciados nesta etapa.

Comparacao QA antes/depois: mesmos cinco deployment IDs, branches/fontes, replicas e crons, sem staged changes. Nenhuma migration/CAS, dispatch/send V2 ou alteracao de politica 701. V1/epoch 1 e dados financeiros nao foram escritos; nao houve nova auditoria SQL e a baseline de banco permanece a ultima registrada. Production e Legacy intactos.

**Parecer:** homologacao de distribuicao e rollback inerte concluida. [Preflight M4.2B atualizado](PLANNER_V2_M42B_ARTIFACT_PREFLIGHT.md) exige decisao separada para preparar/instalar os candidatos QA e revalidar disponibilidade real de rollback; nao autoriza corte.
