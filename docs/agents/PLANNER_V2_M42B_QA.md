# Planner V2 - M4.2B: preflight e aborto controlado

Seguimento M4.2B.0: distribuicao interrompida por plano Hobby sem recurso de registry privado e acesso GHCR nao estabelecido. [Matriz e plano inativo](PLANNER_V2_M42B0_IMAGE_DISTRIBUTION_QA.md). M4.2B continua NO-GO.

**NO-GO. Tentativa abortada antes da etapa 1.** M4.2B foi autorizada pelo operador, condicionada ao preflight integral. A distribuicao remota das imagens certificadas nao passou no gate. Nenhuma migration, deploy, alteracao de guarda ou CAS foi executado. QA continua V1/epoch 1/revision 1, politica 701. Nao foi necessario rollback.

Referencias aprovadas: [M4.2A.4](PLANNER_V2_M42A4_QA.md), [sequencia M4.2B](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md). Fonte do pacote examinado: `9c3f535fbabb7381e60062f771c727119558b7dd`. Fonte dos cinco binarios: `4bf9c21c42080ddec88eabc926fcd93369ed74db`. O pacote original e seus arquivos compactados foram preservados.

## Gate que interrompeu a tentativa

As cinco imagens existem no Docker local e seus IDs/labels coincidem com a certificacao. O inventario aprovado fornece nomes locais `bootsy-m42a4-*`, mas nao uma rota remota homologada de publicacao/pull por digest para o Railway e para o rollback. A configuracao Docker e o credential helper `desktop` retornaram listas de registries vazias.

Uma consulta remota somente leitura da referencia implicita do Worker retornou exit 1:

```text
docker manifest inspect docker.io/library/bootsy-m42a4-worker@sha256:61c7425a0835cf2dad7bc5f2c96a4a24e29fee04c1a590abd0133796b4d550b9

denied: requested access to the resource is denied
unauthorized: authentication required
```

Esse resultado comprova que o acesso ao manifest remoto nao foi estabelecido; nao comprova inexistencia de um repositorio privado. Tambem nao foi encontrada no pacote uma URI remota aprovada diferente que pudesse ser utilizada sem introduzir outra rota de entrega.

O GitHub CLI foi confirmado com rede autorizada: login **valido**, com escopos `gist`, `read:org`, `repo`, `workflow`, sem `write:packages`. A primeira consulta, dentro do sandbox, produziu falso negativo de autenticacao; isso foi corrigido por uma segunda consulta somente leitura. Nao houve renovacao de token ou mudanca de login. Autenticacao GitHub valida nao certifica, por si, publicacao ou pull das imagens no registry escolhido.

**Causa de prontidao:** M4.2A.4 certificou binarios locais e execucao isolada; o transporte dos mesmos artefatos ate o Railway, incluindo os binarios de rollback, ficou sem certificacao. Nao foi substituido por rebuild, outra imagem, workflow novo ou registry improvisado durante esta tentativa.

Recibos: [pacote, imagens e distribuicao](receipts/planner-v2-m42b-preflight-local.json), [servicos QA](receipts/planner-v2-m42b-preflight-services.json).

## Matriz do preflight

| Gate | Resultado observado |
| --- | --- |
| Hashes do pacote e arquivos | PASS: manifest `6839619272dd5de87ffdf6f230dda3b9c096cb87780a377fc141aca700f49805`; tres arquivos compactados conferem |
| Migrations candidatas | PASS local: 17/17 SHA-256 conferem; nenhuma das 17 aplicada no QA, conforme baseline aprovada |
| Imagens candidatas locais | PASS: 5/5 IDs e source SHA conferem |
| Distribuicao/pull remoto dos cinco candidatos e rollback | **FAIL / NOT CERTIFIED**: nenhum registry autenticado cadastrado; manifest remoto do Worker negado; URI remota homologada ausente |
| Servicos existentes | Cinco servicos e deployment IDs anteriores preservados; nenhuma alteracao staged no Railway |
| Autoridade, guarda e politica | V1/1/rev1, guarda fechada hash `aa2550aa103ddfb5b358548255ba07f4`, politica 701 sem mudanca |
| Catalogo e financeiro | Hashes antes/depois identicos; 88 reservas existentes preservadas |
| UNKNOWN | 16 preservados; exposicao maxima reservada US$ 18.451894, **nao custo medido**; nenhuma liberacao ou conversao para zero |
| Handoffs | 7 existentes, todos desabilitados, hash `7cc5a3780b73acda08aa820cca9716a2` preservado |
| Operacoes vivas | No recibo das 23:16:53 UTC: zero jobs RUNNING/QUEUED, zero Watcher jobs RUNNING/QUEUED, zero PENDING e zero autorizacoes que impediriam drain |
| Revisoes | 49 INVESTIGATING, 6 DECIDED, 1 HUMAN na projecao; 41 cases WAITING/POSTPONED. Nenhuma decisao aplicada por esta tentativa |
| ACLs verificadas | anon/authenticated/service_role sem USAGE nos schemas privados `bootsy_planner_v2` e `bootsy_authority` |
| Certificacao completa de RPCs/disposicoes individuais | NAO CONCLUIDA: tentativa interrompida no gate de distribuicao. Nao apresentar contagens como certificacao individual das 16 exposicoes/revisoes |
| Ledger/fronteira | 599 obrigacoes shadow; zero eventos pendentes, zero drift de 96 roots e zero drift de projecao. Ciclo natural V1 em APPLYING na ultima leitura; frame final de corte nao certificado |
| Rollback | Ensaio local V1/5 permanece valido; disponibilidade remota dos cinco binarios nao certificada. Rollback real nao necessario nem executado |

[Recibo real QA antes/depois](receipts/planner-v2-m42b-preflight-qa.json). Leitura final: 01/01/2027 23:22:52 UTC, 20:22:52 BRT. O ciclo V1 continuou naturalmente; nenhum tick, claim, send ou replan artificial foi acionado.

Hashes preservados desde M4.2A.4:

- Politica: `f26160bda3d7b48fdaa3f23a174b2f32`.
- Financeiro: `80bcc5be3ffeba4e50b9148f931a94e7`.
- Produtos: `a11c3ff9c1fa3e7d352eced512c03123`.
- UNKNOWN: `c424211f9ee695fd4d52010971dc4717`.

## Execucao e aceite apos janela

Etapas 1-8 nao iniciadas. Zero migrations/deploys/CAS, zero abertura de guarda, zero bindings/leases/dispatch receipts V2 e zero chamadas pagas artificiais. Production e Legacy intocados. Politica, catalogo, financeiro, decisoes e agentes OFF foram preservados.

Nao houve janela natural V2 para observar. Elegibilidade/admissao por agente, outcomes V2 e progressao canonica apos corte permanecem **NAO OBSERVADOS** nesta tentativa; nao sao apresentados como zero ou SATISFIED. O parecer e NO-GO de preflight, nao aceite operacional apos janela.

## Condicao para uma nova tentativa

Preparar fora do corte uma rota autorizada de registry para os cinco artefatos existentes, com publicacao/pull por digest e instalacao/rollback no Railway comprovados. O pacote deve identificar URIs imutaveis, credenciais/roles adequados e pins V1/1, DRAINING/2, V2/3, DRAINING/4, V1/5, sem expor segredos. Preservar os artefatos certificados; qualquer substituicao exige nova certificacao, nao uma escolha durante o corte.

Depois, repetir o preflight integral, incluindo ACLs de RPCs, disposicoes individuais, fronteira final e drain, antes de qualquer instalacao ou CAS. Esta tentativa nao fez essas correcoes, em cumprimento ao criterio de aborto.

Somente documentacao e recibos foram adicionados ao workspace. Nao houve mudanca de codigo executavel ou infraestrutura; suites de codigo nao foram reexecutadas para essa alteracao documental. Os testes M4.2A.4 anteriores permanecem evidencia de isolamento, nao evidencia de execucao V2 em QA.
