# Auditoria do Browser Worker e reconciliação Compass MY2027

## Controles verificados

| Controle | Resultado |
| --- | --- |
| Autenticação | API de trabalhos exige bearer de pelo menos 32 bytes, comparado em tempo constante para valores do mesmo comprimento. /healthz divulga apenas prontidão. Nenhum token entra nos logs de trabalho. |
| Isolamento | Um Chromium com sandbox e contexto novo por execução, sem perfil pessoal, cookies herdados, service workers ou downloads. WebSockets são fechados antes de se conectar. |
| Origem e SSRF | A API aceita um identificador registrado de fonte. A primeira requisição HTTP de cada rota usa HTTPS, GET/HEAD e host/caminho permitidos. A interceptação do Playwright pode não alcançar saltos de redirecionamento, e a verificação textual do host não valida o IP de destino. São necessários controles de saída no ambiente hospedado para bloquear destinos privados, reservados e metadados, inclusive após DNS e redirecionamentos. |
| Orçamento | A captura anterior registrou 169 requisições admitidas de 300, uma navegação de uma permitida e 289 linhas de um teto de 1.000. A telemetria contabiliza admissões, sem evidência histórica por salto. |
| Tempo e limpeza | Limite padrão de 120 s por trabalho e 12 s por operação. Timeout, cancelamento e status de bloqueio encerram o Chromium. O caminho de finalização também fecha o navegador. |
| HTTP 403 | A resposta encerra a sessão como BLOCKED, sem retentativa. O comportamento também vale para 401, 407, 429 e 451. |
| Idempotência | O ID de entrada reaproveita o resultado enquanto retido. A fila retém até 100 registros e perde estado ao reiniciar. |
| Cancelamento | Em fila, marca CANCELLED. Em execução, propaga AbortSignal, fecha o navegador e mantém o resultado final consultável enquanto retido. |
| Memória | A medição local no cgroup do contêiner, durante a regressão sintética offline com Chromium, foi 251.248.640 bytes de pico, cerca de 240 MiB. Inclui Node, Chromium e cache contabilizado no cgroup. O teto testado foi 1 GiB e a quota foi 1 vCPU. A captura real anterior mediu apenas RSS do Node, 162 MiB. |

## Reconciliação QA

Consulta SELECT ao catálogo QA em 2026-12-04. A amostra contém 320 specs ativas e seis aliases
confirmados vigentes. Cinco aliases têm escopo Ford. O alias global é de largura e ficou fora
da amostra de equipamentos. A consulta Jeep Compass encontrou produtos MY2025 e MY2026,
com zero produtos MY2027. Os códigos MVS das cinco versões identificam a fonte da fabricante.
Todos os vínculos com produtos canônicos ficam pendentes.

A correspondência comprovada nesta passagem é de dicionário: rótulo normalizado único e
tipo binário compatível. As dez correspondências repetem EX_0011 e SF_0022 nas cinco versões.
O relatório detalhado conserva todos os itens, os componentes sugeridos, candidatos, URL
e data. As categorias abaixo consideram somente a classificação canônica comprovada.
Itens sem correspondência única ficam sem categoria canônica atribuída. As buscas de
alias e possíveis specs novos usam similaridade lexical como triagem para revisão humana.
O silêncio da triagem não comprova ausência no catálogo.

| Versão | Linhas | Equip. | Exatos | Compostos | Aliases candidatos | Possíveis novos | Ambíguos | Condicionais |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sport Flex | 42 | 41 | 2 | 4 | 11 | 19 | 4 | 1 |
| Longitude Flex | 53 | 52 | 2 | 5 | 17 | 24 | 4 | 0 |
| Blackhawk Hurricane Flex | 71 | 70 | 2 | 3 | 23 | 35 | 7 | 0 |
| Longitude Night Eagle MHEV | 55 | 54 | 2 | 4 | 19 | 25 | 4 | 0 |
| Serie S MHEV | 68 | 67 | 2 | 3 | 23 | 33 | 6 | 0 |
| Total | 289 | 284 | 10 | 19 | 93 | 136 | 25 | 1 |

Cada versão tem duas correspondências de Segurança, zero aliases confirmados reutilizados
e, respectivamente, 39, 50, 68, 52 e 65 itens com categoria canônica pendente.
Os compostos incluem rodas e pneus com medidas, airbags com quantidade e posições,
transmissão com número de marchas e telas com diagonal. O farol de neblina obrigatório no
S-Design permanece condicional. A ausência de produto MY2027 impede uma comparação com
valores canônicos já cadastrados para estes MMVs. A análise deixa pacotes/opcionais pendentes
e mantém PARTIAL.

## Preparação Railway QA

Serviço privado, uma réplica, 1 vCPU, 1 GiB de memória e concorrência 1. Use o
Dockerfile do worker e /healthz como healthcheck de implantação. O processo escuta PORT e
BROWSER_WORKER_HOST. Configure BROWSER_WORKER_TOKEN como segredo interno, mantenha
BROWSER_WORKER_JEEP_APPROVED=false no primeiro boot e use os limites da documentação
principal. O healthcheck confirma prontidão da API; valide a sandbox e as restrições de
egress do ambiente com uma execução sintética antes de aprovar navegação real.

Em caso de regressão, pause a entrada do orquestrador, cancele os trabalhos ativos e
reverta para a imagem anterior validada. Revise o conjunto de variáveis restaurado pelo
Railway e mantenha a fonte desabilitada durante a verificação. Reenvie pelo orquestrador os
trabalhos sem resultado persistido. Queue, idempotência, retries e revisão duráveis ficam
para a Sprint 28. Nenhum deploy foi feito nesta etapa.

Referências: [Redirecionamentos no Playwright](https://playwright.dev/docs/network#redirects), [Railway Healthchecks](https://docs.railway.com/deployments/healthchecks) e
[Railway Deployment Actions](https://docs.railway.com/deployments/deployment-actions).

## Comparação de regressão com a branch-base

Comparação em Node 22 entre sprint-27-spec-agent em 3c0af50 e o branch do PR.
Os seis erros de lint em core ocorreram dos dois lados e o diff não altera packages/core.
A execução padrão de core reportou 12 falhas na base e 15 no PR. Os três resultados
adicionais eram timeouts de 5 s. A repetição serial das três suítes comerciais,
com o timeout padrão, passou 67/67 nos dois checkouts. A formatação reportou 956
arquivos na base e 996 no PR. Nenhum warning consta nos arquivos alterados nesta
auditoria. Os 78 testes de configurador, lint do worker, typecheck e build passaram.
O Dockerfile passou docker build --check e o healthcheck chegou a healthy com o
healthcheck em formato exec e o código atualizado montado na imagem local.

## Hardening de egress

Cada execução local aprovada cria um proxy CONNECT em loopback e configura Chromium para
usá-lo inclusive para destinos em loopback. O proxy só admite nomes DNS exatos do registro
do fabricante na porta 443. HTTP em claro, IP literal, outros hosts e portas são recusados.
O proxy consulta A e AAAA, recusa a resposta inteira se houver endereço privado, de
metadados, local ou reservado e conecta usando apenas o IP numérico aprovado. Antes de
responder 200 ao túnel, compara o endereço remoto do socket com o IP fixado. Cada novo
túnel valida o DNS novamente. Chromium mantém a validação TLS para o hostname original.

O proxy limita túneis simultâneos e acumulados. Fechar a execução cancela o DNS, destrói
os sockets e fecha o navegador. Chromium usa uma sandbox ativa e recebe apenas variáveis
de ambiente de plataforma. O worker desabilita QUIC, limita WebRTC sem proxy, bloqueia
WebSockets, downloads e service workers e mantém a política de URLs e os orçamentos no
Playwright. O proxy trata novas autoridades de redirecionamento. As regras de caminho e
método continuam no Playwright, que pode sinalizar redirecionamentos após a emissão da
requisição. Um túnel TLS já aberto para um IP público aprovado não permite inspecionar
caminho ou método HTTP.

### Bloqueio do ambiente hospedado

A API de trabalhos retorna HOSTED_EGRESS_UNVERIFIED se a configuração tentar habilitar a
fonte. Alterar BROWSER_WORKER_JEEP_APPROVED só aprova a fonte e não remove a trava hospedada.
Os flags do Chromium e o proxy de aplicação não impõem uma política de rede ao processo
ou ao contêiner. A documentação do Railway descreve rede privada, egress IPv4/IPv6 e IP
estático de saída. Não identificamos uma regra verificável que obrigue todo o tráfego do
Chromium a passar pelo proxy nesta arquitetura.

Uma topologia elegível deve bloquear por padrão o tráfego direto do processo do navegador
e permitir somente seu proxy validado. Isso pode ser imposto pelo firewall de um ambiente
que controle namespaces de rede e pelo gateway de saída com política de IP e DNS próprios.
Um proxy remoto sem bloqueio de rotas diretas não atende ao requisito. O teste do ambiente
deve provar que IPv4, IPv6, UDP, DNS direto, rede privada e metadados são inacessíveis ao
Chromium, que as conexões permitidas chegam apenas pelo proxy e que a sandbox continua ativa.
O teste local com Docker sem rede externa verifica o código com fixtures, sem comprovar a
topologia de saída do Railway. A fonte permanece desabilitada no Railway.

Em rollback, mantenha a aprovação de fonte desativada, pause novos trabalhos, cancele os
ativos e reverta para o último artefato que mantenha o bloqueio. Se voltar a uma imagem
anterior à trava, confirme a fonte desativada antes de permitir tráfego e mantenha o
isolamento de rede. Nenhum deploy ou ajuste de variáveis compartilhadas foi executado.

Referências: [Rede de saída do Railway](https://docs.railway.com/networking/outbound-networking)
e [redirecionamentos do Playwright](https://playwright.dev/docs/network#redirects).

### Validação do hardening

Node 22 executou 109 testes de configurador, lint dos arquivos do worker e TypeScript.
O build do monorepo passou. O lint e os testes globais pararam em core, sem mudanças
neste pacote, e a formatação global apontou 996 arquivos. Docker executou 32 testes
sintéticos sem acesso externo, com seccomp e sandbox Chromium. O teste verificou
que Chromium encaminha ao proxy uma autoridade com DNS privado simulado, sem
abrir socket upstream. A inspeção de /proc após a suíte não encontrou processos
Chromium restantes. A regressão não fez navegação real na Jeep.
