# Browser Worker da Sprint 27

O processo roda fora do Next.js. O servidor mantém uma fila limitada em memória e entrega
`configurator-full-capture-v1` em `result.batch`, com o relatório existente em `result.report`.
O registro autoriza uma fonte fixa por identificador. A configuração inicial mantém a fonte
bloqueada até aprovação explícita para diagnóstico local. A API hospedada mantém a fonte bloqueada enquanto o egress não for verificável. A execução local usa o
mesmo adaptador em Chrome visível.

## Jeep Compass BR MY2027

O adaptador seleciona São Paulo no campo Cidade. Cada clique precisa confirmar a versão em
“Seu carro” e a lista integral precisa corresponder, na mesma ordem, à resposta FEATURED
que a própria página solicitou para o código MVS, mercado e ano. O catálogo MVS observado
usa os nomes Sport T270 e Longitude T270 para os cartões Flex 2027. O código da fabricante
e a URL da resposta de equipamentos acompanham a captura como campos opcionais compatíveis
com o contrato v1. Isso identifica a versão na fonte. O produto canônico precisa de resolução
independente.

O normalizador já separa metadados MY, deduplica, conserva condições como evidência a revisar
e usa preço nulo quando indisponível. A integração de leitura em
`browser-worker-handoff.ts` recebe o catálogo e os aliases confirmados do chamador e oferece
o documento existente do Spec Agent quando há um alvo resolvido. A execução pública do worker
retorna a captura e o relatório. O consumidor ainda precisa chamar a integração usando seu
próprio contexto recebido do catálogo. Pacotes e opcionais continuam sem confirmação de
cobertura. Uma execução Jeep que obtém equipamentos retorna PARTIAL.

## Executar

Após `pnpm install --frozen-lockfile`, rode o CLI com Node 22:

```powershell
$env:BROWSER_WORKER_JEEP_APPROVED = 'true'
$env:BROWSER_WORKER_HEADED = 'true'
$env:BROWSER_WORKER_CHROME_PATH = 'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe'
pnpm --filter @compra-car/agents exec tsx configurator/browser-worker-cli.ts compass-result.json
```

O arquivo de saída precisa ser novo. `batch` contém o documento para o CLI
`complete-capture-cli.ts`. Uma coleta vazia permanece registrada no resultado do worker e
não é enviada ao importador, que exige pelo menos uma captura.

```sh
docker build -f scripts/agents/configurator/Dockerfile -t compra-car-browser-worker .
curl -fsSLo playwright-seccomp.json https://raw.githubusercontent.com/microsoft/playwright/v1.63.0/utils/docker/seccomp_profile.json
docker run --rm --init --memory=1g --shm-size=256m -p 127.0.0.1:8080:8080 --security-opt seccomp=playwright-seccomp.json \
  -e BROWSER_WORKER_TOKEN -e BROWSER_WORKER_JEEP_APPROVED compra-car-browser-worker
```

O navegador usa sandbox Chromium com o [perfil seccomp do Playwright](https://playwright.dev/docs/docker#crawling-and-scraping). O perfil padrão do Docker Desktop rejeitou a inicialização da sandbox no teste local. O runtime Linux precisa permitir a criação dos namespaces
necessários para Chromium como usuário sem privilégios. Valide a execução no runtime de
destino antes de liberar o piloto.

## API interna

As rotas de trabalhos exigem `Authorization: Bearer <token>`. O healthcheck `GET /healthz` expõe apenas prontidão.

| Método | Caminho | Entrada ou resultado |
| --- | --- | --- |
| POST | /runs | JSON com `id` (chave de idempotência e correlação) e `sourceId: "jeep-compass-2027"`. Retorna 202 para nova execução ou 200 para ID ainda retido. |
| GET | /runs/{id} | Estado atual ou resultado com telemetria, cobertura e evidência. |
| DELETE | /runs/{id} | Cancela execução em fila ou solicita cancelamento de uma sessão em execução. |

Os estados do contrato são QUEUED, RUNNING, COMPLETED, PARTIAL, BLOCKED, FAILED e CANCELLED.
A fila e a idempotência são locais ao processo e limitadas a 100 registros. Registros terminais
podem ser removidos quando o limite é atingido. A orquestração da Sprint 28 deve manter
idempotência e estado duráveis. O worker tem uma tentativa por execução e não repete
bloqueios de fonte.

| Variável | Valor inicial |
| --- | --- |
| BROWSER_WORKER_TOKEN | Obrigatória no servidor, pelo menos 32 bytes |
| BROWSER_WORKER_JEEP_APPROVED | false. Ative somente para fonte e ambiente aprovados |
| BROWSER_WORKER_HOST / PORT | 127.0.0.1 / 8080. A imagem usa 0.0.0.0 |
| BROWSER_WORKER_CONCURRENCY | 1 |
| BROWSER_WORKER_DURATION_MS / BROWSER_WORKER_STEP_MS | 120000 / 12000 |
| BROWSER_WORKER_REQUESTS / BROWSER_WORKER_EVIDENCE | 300 / 1000 |
| BROWSER_WORKER_RSS_MB | 256 para o processo Node |
| BROWSER_WORKER_TEST_CHROME | Caminho do Chrome para a regressão sintética opt-in |

A métrica RSS mede o processo Node. A memória total incluindo Chromium depende do limite
do contêiner. Reserve inicialmente 1 GiB e 1 vCPU para uma execução concorrente e meça no
piloto. O custo de IA é zero. O custo de hospedagem depende do consumo medido e do plano.

## Plano de Railway QA

Crie um serviço privado separado, com o Dockerfile acima e concorrência 1. Configure um
segredo exclusivo e mantenha o acesso à fonte desabilitado no primeiro deploy. Verifique
restrições de rede e disponibilidade da sandbox Chromium usando uma página sintética.
Depois de demonstrar egress obrigatório pelo proxy, verificar a sandbox e aprovar o acesso da origem Railway à fonte, rode um único trabalho Jeep e
inspecione cobertura, tempo, memória e bloqueios. Encaminhe o resultado para revisão em
modo de leitura, usando as interfaces do Spec Agent e do catálogo existentes. Nenhuma
migração ou ativação de escrita faz parte do piloto.


## Captura local verificada

A execução Chrome com Node 22 verificou cinco versões e 289 linhas brutas. Foram 284 equipamentos e cinco metadados de ano, sem duplicatas. Uma observação condicional do Sport foi marcada para revisão. A execução durou 8,45 s e enviou 169 requisições permitidas, com pico RSS Node de aproximadamente 162 MiB. O preço ficou nulo nas cinco versões.

## Validação local

- Node 22: 78 testes de configurador, TypeScript e ESLint dos arquivos novos.
- Docker Desktop: a regressão sintética passou sem rede externa com o perfil seccomp oficial. O smoke da API no contêiner aceitou o trabalho e bloqueou a fonte desabilitada antes de iniciar o navegador.
- Monorepo: typecheck e build passaram. Lint e testes globais falharam em core, cujos arquivos não foram modificados. Houve 10 falhas nos testes globais de core. A checagem global de formatação também falhou.
- Railway QA: pendente validar se a infraestrutura permite habilitar a sandbox Chromium com as permissões necessárias.

Consulte [a auditoria, o bloqueio de egress, a reconciliação QA e o procedimento de rollback](S27_BROWSER_WORKER_AUDIT.md).
