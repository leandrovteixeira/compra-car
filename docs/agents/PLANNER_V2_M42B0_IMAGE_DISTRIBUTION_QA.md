# M4.2B.0 - Image Distribution Certification

Investigacao posterior, sem alterar este parecer GHCR: [estrategia alternativa Git/build no Hobby](PLANNER_V2_M42B_ALTERNATIVE_RELEASE_STRATEGY.md). Novos artefatos exigem homologacao propria; nenhum build ou deploy realizado.

**NO-GO. Interrompido antes de publicacao.** M4.2B nao foi reapresentado. QA permanece V1/epoch 1/revision 1; politica 701, guarda V2 e servicos ativos inalterados.

## Bloqueios confirmados

1. **Railway: plano Hobby.** A leitura de `get_bill` confirmou `plan=hobby` no workspace que contem Compra Car QA. O recurso de credenciais para registries privados exige Pro; a rota GHCR privada nao esta disponivel no plano observado. [Requisito oficial Railway](https://docs.railway.com/builds/private-registries#requirements).
2. **Publicacao direta GHCR sem credencial apropriada.** GitHub CLI esta autenticado, com `gist`, `read:org`, `repo`, `workflow`. Nao ha `write:packages` ou `read:packages`; Docker e credential helper `desktop` retornaram listas de registries vazias. O login de repositorio nao foi tratado como autorizacao de pacote. Tokens existentes nao foram modificados.
3. **Leitura privada pelo Railway nao certificada.** Nao houve teste de pull de nenhuma das cinco referencias privadas, nem do rollback V1/5. O recurso de registry privado do plano esta bloqueado e uma credencial/grant de leitura dos cinco pacotes ainda precisa ser estabelecida. O conector omite valores de registry credentials; nenhum valor foi solicitado ou registrado.

A restricao 7 determina a interrupcao por falta de permissao, credencial ou recurso de plano. Nenhum pacote foi publicado como publico para contornar esses bloqueios; nenhum plano foi alterado.

Recibo: [acessos e plano](receipts/planner-v2-m42b0-registry-access.json). Somente o campo de plano foi preservado da consulta de billing; valores de conta, consumo e faturas nao fazem parte do recibo.

## Identidade local e destinos propostos

Fonte dos cinco artefatos: `4bf9c21c42080ddec88eabc926fcd93369ed74db`. Os cinco IDs conferem com a certificacao M4.2A.4. Todos apresentam descritor `application/vnd.oci.image.index.v1+json` e plataforma executavel observada `linux/amd64`.

**As referencias abaixo sao propostas, nao publicadas e nao verificadas remotamente.** Nao devem ser configuradas nos servicos. O digest e o indice OCI local esperado; nao e um atestado de existencia/acesso GHCR. Referencias remotas verificadas permanecem `null` no plano.

| Servico Railway | Referencia imutavel proposta | Acesso privado Railway / rollback |
| --- | --- | --- |
| Web | `ghcr.io/leandrovteixeira/bootsy-m42a4-web@sha256:17ad7f2150b1e09e0e000eae23a0fbb3fa2911f1a6bb595b5bb1f189eb6d8214` | BLOQUEADO / nao certificado |
| Worker | `ghcr.io/leandrovteixeira/bootsy-m42a4-worker@sha256:61c7425a0835cf2dad7bc5f2c96a4a24e29fee04c1a590abd0133796b4d550b9` | BLOQUEADO / nao certificado |
| Scheduler | `ghcr.io/leandrovteixeira/bootsy-m42a4-scheduler@sha256:59a9f9e974907643e1c8724b082ed1ce6101de3fe81496ca0ef85a7050f72f21` | BLOQUEADO / nao certificado |
| Consumer | `ghcr.io/leandrovteixeira/bootsy-m42a4-consumer@sha256:8be4d6dd9c08e4922c581379ef944e3f162cf296814871163beaed349bc277f4` | BLOQUEADO / nao certificado |
| AI Worker legado | `ghcr.io/leandrovteixeira/bootsy-m42a4-ai-worker@sha256:2d0e623e6a0317bdad5916a7a3921a287913b38f2abdd85e7481fb84d0168158` | BLOQUEADO / nao certificado; manter OFF |

[Inventario local observado](receipts/planner-v2-m42b0-local-images.json) inclui descritores, CMD/working directory e **diff IDs descomprimidos** do rootfs. Estes nao sao confundidos com digests de blobs comprimidos do registry. Os membros completos do indice/attestations e os manifests remotos nao foram enumerados/certificados nesta tentativa interrompida.

Nenhum rebuild, retag, push, pull remoto ou remocao foi executado. As imagens e tags locais originais permanecem preservadas.

## Credenciais necessarias - somente tipos e referencias

| Finalidade | Requisito | Referencia planejada sem valor |
| --- | --- | --- |
| Publicacao por CLI | Credencial GHCR apropriada; para o caminho direto, PAT classic com `write:packages`, limitado ao necessario | `GHCR_PUBLISH_CREDENTIAL` |
| Leitura pelo Railway | PAT classic `read:packages` e acesso de leitura a cada pacote privado; recurso de registry privado habilitado | `GHCR_PULL_CREDENTIAL`, no campo de registry do Railway, nao no ambiente da aplicacao |
| Publicacao por Actions, caso escolhida posteriormente | `GITHUB_TOKEN` do repositorio com permissao `packages:write`, importando os artefatos existentes sem build | Nao criado, configurado ou executado nesta tentativa |

A documentacao GitHub distingue PAT classic e autenticacao por workflow. Nao ampliar automaticamente o OAuth atual nem conceder `delete:packages` ou `repo` por conveniencia. [Autenticacao GHCR e escopos](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry#authenticating-to-the-container-registry). Railway documenta `read:packages` para GHCR. [Configuracao GHCR Railway](https://docs.railway.com/builds/private-registries#github-container-registry-ghcr).

## Configuracoes e rollback preparados, sem ativacao

O [plano local inativo](../../ops/planner-v2/m42b0-distribution-plan.json) contem os cinco service IDs, comandos certificados, fontes atuais observadas, destinos propostos e 25 perfis explicitos: cinco servicos em cinco fases. `applyAllowed=false`, `activate=false` e `verifiedRemoteReference=null` impedem que isso seja apresentado como uma configuracao pronta para aplicar. O arquivo e uma especificacao de intencao, nao payload de API do Railway.

| Fase planejada | Autoridade explicita | Epoch explicito |
| --- | --- | ---: |
| Preparacao V1 | V1 | 1 |
| Drenagem antes de V2 | DRAINING | 2 |
| Operacao V2 | V2 | 3 |
| Drenagem antes de rollback | DRAINING | 4 |
| Rollback V1 | V1 | 5 |

Todos os perfis exigem `BOOTSY_PLANNER_REQUIRE_EXPLICIT=true`. O mesmo binario/digest deve ser usado em V1/1, V2/3 e V1/5. Nunca consultar e adotar automaticamente outro epoch. Se a baseline mudar, revisar os pins explicitamente antes de qualquer ativacao. O AI Worker legado continua desabilitado; nao ha alteracao de agente OFF ou de politica 701.

A futura instalacao deve usar o CMD certificado da imagem e evitar herdar overrides de build/start do antigo source Git. Replica e cron observados devem ser preservados; os crons de polling nao alteram as quatro janelas do Flight Control. Nenhum override, source, variavel ou secret foi modificado ou staged no Railway agora.

## Plano de distribuicao apos resolver os bloqueios

1. Confirmar recurso de registry privado, caminho autorizado de publicacao, credencial/grants de leitura e ownership do namespace/pacotes. Nao modificar plano, tokens ou visibilidade sem a autorizacao necessaria.
2. Transferir os indices OCI existentes com todos os manifests/blobs referenciados, sem build, nova label, filtro de plataforma ou exclusao dos originais. Manter os pacotes privados. Verificar colisao de tags antes de qualquer escrita.
3. Conferir remotamente indice, config, plataformas, blobs e diff IDs; preservar attestations quando presentes. Se a transferencia alterar o indice ou descartar conteudo, interromper em vez de substituir silenciosamente o artefato certificado.
4. Certificar acesso Railway aos cinco digests e aos mesmos binarios de rollback sem deployment nem mudanca de source ativo. Se o contrato da plataforma nao oferecer verificacao sem deploy, registrar essa limitacao; nao declarar PASS por login local.
5. Substituir os campos pendentes por URIs realmente verificadas e concluir a matriz de acesso. Somente depois reapresentar o preflight M4.2B. Nenhuma etapa de corte faz parte de M4.2B.0.

## Preservacao e validacao desta tentativa

[Leitura QA 02/01/2027 00:28 UTC, 01/01/2027 21:28 BRT](receipts/planner-v2-m42b0-qa-readonly.json): V1/1/rev1, politica 701, zero bindings/leases/dispatch receipts V2, 16 UNKNOWN, 88 reservas, 599 obrigacoes shadow, ciclo COMPLETE e zero eventos pendentes/drift. Hashes de politica, catalogo e financeiro iguais aos recibos anteriores.

As cinco fontes Git ativas e seus deployments foram apenas lidos; nenhum staged change. Nenhuma migration, deploy, CAS, DRAINING, abertura de guarda, alteracao de plano ou token. Production e Legacy intocados. Nenhum teste de aplicacao foi reexecutado: so foram produzidos documentos, recibos e uma especificacao local nao ativavel. JSON, referencias e identidades locais foram verificados; isso nao equivale a certificacao remota.

**Parecer:** M4.2B.0 incompleta por bloqueios de acesso/recurso, M4.2B permanece NO-GO. Nao ha URIs remotas certificadas para entregar nesta tentativa.
