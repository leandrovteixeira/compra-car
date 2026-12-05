# Sprint 27 — Recuperação e preparação final do piloto QA

Data: 2026-12-05. Resultado: preparação documental concluída; execução do piloto **NO-GO** até resolver os pré-requisitos abaixo. Nenhuma operação de escrita remota foi realizada nesta recuperação.

## Estado recuperado

O PR #33 foi consultado pelo conector GitHub: aberto, draft, branch `feature/s27-configurator-evidence-foundation`, HEAD `d270e9e8e6fcb8762fa4ccddbfb422d75cf62ae1`. A worktree `.worktrees/sprint27`, branch local `work-s27-review-integration`, tinha exatamente esse HEAD, sem modificações ou arquivos não rastreados. Nenhum commit dessa worktree estava ausente das referências remotas locais; a confirmação independente do HEAD veio do GitHub. Não houve implementação interrompida a reaplicar.

Inventário somente de leitura, antes de qualquer edição:

| Worktree | Branch / estado | HEAD recuperado |
| --- | --- | --- |
| `C:/Dev/compra-car` | `sprint-10r-autonomous-import`, alterações e arquivos não rastreados preservados | `836056fd` |
| `.worktrees/s27-baseline` | detached, limpa | `beda9ad6` |
| `.worktrees/sprint27` | `work-s27-review-integration`, limpa | `d270e9e8` |
| `compra-car-sprint20` | `sprint-20-mmv-discovery-agent`, limpa | `285a1e3e` |
| `C:/Dev/compra-car-17r` | `sprint-17r-catalog-visibility`, limpa | `4d4840c3` |
| `C:/Dev/compra-car-agent-platform` | `sprint-19b-agent-platform`, limpa | `3c7a82c2` |
| `C:/Dev/compra-car-MMV-agent` | `sprint-19a-mmv-discovery-agent`, limpa | `0b81aa89` |
| `C:/Dev/compra-car-price-agent` | `sprint-22-price-agent-local`, limpa | `b4755401` |
| `C:/Dev/compra-car-s24` | `sprint-24-watcher-local`, limpa | `8043256f` |

As worktrees limpas também tiveram arquivos não rastreados verificados. A raiz contém trabalho de outras sprints, inclusive uma exclusão documental já existente; nada foi sobrescrito, restaurado ou incluído nesta entrega. Não foram encontrados commits exclusivos locais nas worktrees isoladas em relação às referências remotas disponíveis. Isso não certifica a atualização remota das outras sprints, que não foram sincronizadas.

## Evidências recuperadas e validação

Os relatórios ignorados em `.local-reports/s27` e `final-qa` foram preservados. O marco persistente, os contratos e as limitações continuam descritos em [S27_PERSISTENT_REVIEW_ACCEPTANCE.md](S27_PERSISTENT_REVIEW_ACCEPTANCE.md).

- `persistent-full-schema-final.log`: restauração integral, instalação dos drafts, JWT real GoTrue/PostgREST, RLS, sessão revogada, ator substituído, importação concorrente, selos imutáveis, cinco recibos canônicos e FIPE serial com rollback passaram.
- `full-schema-parity.json` contém `{}`. Nesta recuperação, `buildQaSchema` foi executado novamente sobre o snapshot local: o hash lógico reproduziu `7b0354eb50a491d2dc4ff6edb3299f83ab05846ea4f005622e914e2bffcb08fe`, com 203 relações, 2.212 colunas e 224 funções. O SHA-256 dos bytes do JSON é diferente por definição: `4e94a696c2b0a1096b77d56e09a4acf6922efc5aaf57730bbe84a81252f405ce`. Esse arquivo contém esquema, não a captura OEM.
- Rodada recuperada `final-qa`: configurador 122 testes aprovados e sete ignorados; typecheck nove tarefas aprovadas; lint seis erros conhecidos; formatação 367 arquivos; teste global terminou com timeouts de workers; build falhou por `spawn EPERM`. O arquivo `auth.log` termina no início do Vitest e não comprova conclusão.
- O marco anterior registrou dez falhas core e seis adapter reproduzidas no baseline. Os timeouts da rodada interrompida não são classificados automaticamente como essas mesmas falhas.
- GitHub Actions confirmou sucesso do workflow de push do HEAD recuperado: [execução 47525402800](https://github.com/leandrovteixeira/compra-car/actions/runs/47525402800), incluindo build, testes direcionados e compatibilidade SQL. O endpoint de status combinado estava vazio; não equivale a ausência de CI.

Não se repetiu a validação pesada PostgreSQL/Auth: implementação e SQLs continuam no mesmo commit validado. Esta continuação altera apenas documentação. O Node local recuperado é 24.18.0; o projeto e a CI usam Node 22. Não há confirmação nova de login real no gateway QA.

## Captura original e manifesto protegido

**PENDENTE — originais não localizados.** Foram pesquisados nomes de captura/Compass/Jeep/configurador/snapshot nas worktrees, anexos disponíveis e diretório temporário do usuário, além dos JSONs de `.local-reports`. Os relatórios históricos descrevem cinco versões, 289 linhas, 284 equipamentos e cinco metadados MY; isso não substitui os bytes originais. Não foram recuperados capture, snapshot de identidades ou manifesto confiável correspondentes. Nenhum dado sintético foi promovido a evidência real.

Não é possível atestar hashes, datas, URLs, integridade, ACLs ou imutabilidade desses originais. O manifesto operacional `compass-my2027-source.json` **não foi fabricado**. Para provisioná-lo, o operador deverá:

1. Recuperar a captura original e o snapshot de identidades com proveniência, timestamps e URLs específicos de cada versão; preservar os arquivos de origem. Validar os pares `675CA21`, `675CD21`, `6751LZ1`, `675CD01`, `675CJ01`, MY2027, rótulos e contagens; nenhuma evidência pode ser trocada entre versões.
2. Preparar um diretório protegido fora do Git com esses dois arquivos e o manifesto fixo. Seu contrato é `capture: { file, sha256 }` e `identities: { file, sha256 }`; os hashes são SHA-256 dos bytes completos, em hexadecimal minúsculo. Os caminhos devem permanecer dentro da raiz configurada.
3. Conferir proprietário, ACLs herdadas e efetivas do diretório e dos arquivos: identidade do worker somente com leitura, sem escrita/substituição/remoção ou permissão de alterar ACL; escrita apenas pelo provisionador autorizado. Arquivo marcado read-only, sozinho, não comprova imutabilidade. Registrar essas evidências localmente, nunca segredos no Git.
4. Registrar separadamente o hash aprovado do próprio manifesto e os hashes dos arquivos; impedir que o mesmo ator substitua manifesto e fontes. O loader verifica os hashes declarados e a contenção por realpath, mas não implementa ACLs nem uma âncora externa de aprovação. Os selos SQL protegem a persistência após a ingestão, não o diretório anterior a ela.
5. Executar somente `loadTrustedCompassOriginals` para a validação offline, sem invocar o importador com execução habilitada; conferir cinco findings e 15 evidências. A evidência deve satisfazer o limite de idade de sete dias na materialização. Se estiver vencida, interromper e obter nova captura autorizada, sem alterar datas ou ampliar o limite silenciosamente.

## Revisão final dos contratos e segurança

A inspeção do loader, adapter autenticado e drafts confirmou os controles documentados: o cliente verifica o token original com Auth e compara o usuário esperado; o token original segue ao PostgREST; ator e sessão são derivados no banco, com perfil ativo. Os RPCs autenticados não aceitam substituição do administrador por parâmetro. Chaves privilegiadas permanecem no servidor. Helpers internos com ator não constituem uma API autenticada alternativa.

Fila MMV e materialização usam scopes persistentes, revisão otimista, fingerprint, locks em ordem, recibos e rollback transacional. Aprender usa alias global normalizado e lock compartilhado entre os dois RPCs; Vincular exige produto resolvido; Ambos deve falhar integralmente se qualquer efeito falhar. A cobertura dos testes recuperados está no aceite persistente; não foi executada uma nova mutação em QA.

Os drafts continuam sujeitos a revisão e autorização de instalação conjunta. Não aplicar apenas um RPC sem seus guards, binder e wrappers autenticados. Não há migração nova nesta entrega.

## Plano operacional sujeito a autorização

Antes de qualquer fase: resolver originais/manifesto e ACLs, revisar os drafts exatos, obter autorização explícita para instalação e escrita limitada, verificar sessão Auth/gateway QA somente por leitura e reconciliar os 12 findings antigos sem MVS. Manter `CANONICAL_SPEC_REVIEW_ENABLED=false`, `HOSTED_EGRESS_UNVERIFIED` e cobertura `PARTIAL` até os respectivos aceites separados. Habilitar gates exige autorização própria.

### Fase A — Materializar cinco findings MMV

Importar uma única fonte validada pelo worker confiável e materializar cinco casos de revisão; não aceitar MMV. Tabelas afetadas: `agent_runs`, `agent_findings`, `agent_evidence`, `agent_review_cases` e `s27_review_private.source_seals`. Gate privado é controle de operação, não autorização implícita para mudá-lo.

Aceite: cinco MVS distintos, cinco findings originais, 15 evidências, cinco casos persistentes com revisão/fingerprint rastreáveis; replay não duplica; zero alteração canônica, produto, alias ou job FIPE. Comparar recibos e contagens antes/depois por leitura.

Interromper por hash divergente, fonte vencida/futura, URL ou MVS incompatível, conflito com caso anterior, revisão concorrente ou sessão inválida. Falha transacional deve deixar zero efeito parcial. Após commit, desligar gates e preservar selos/evidências; não apagar registros para simular rollback. Eventual correção deve ser nova revisão auditável, previamente aprovada.

### Fase B — Um MMV e encaminhamento FIPE

Escolher explicitamente um dos cinco casos. Aceitar apenas esse MMV pelo fluxo individual existente; conferir UUID canônico e identidade completa no recibo e na leitura posterior. Não transportar um ID legado como UUID canônico.

Tabelas afetadas: casos, eventos `agent_decision_events`, projeções/findings/runs e tabelas canônicas alcançadas pelas funções s26 existentes. O recibo deve identificar os alvos exatos; confirmar a lista no SQL aprovado antes da execução. A intenção FIPE é durável no recibo, não um job executado. Somente uma autorização posterior para dispatcher pode afetar sua fila de jobs.

Aceite: exatamente um MMV confirmado, quatro casos sem aceite, recibo idempotente com UUID correto; encaminhamento dirigido somente a esse UUID. Verificar oficialmente FIPE MY2027; não inferir código ou reutilizar MY2026. Respeitar um job ativo por agente/mercado/marca, processando intenções serialmente.

Interromper por múltiplos alvos, conflito de identidade, UUID ausente, replay divergente, job de marca ativo ou FIPE não confirmado. Falha na transação reverte os efeitos. Após commit, pausar o encaminhamento e solicitar correção canônica auditada; não excluir MMV, evento ou recibo. Jobs já iniciados exigem procedimento próprio autorizado, sem reenvio automático.

### Fase C — Revisão individual de specs

Entrada: FIPE, MY2027 e produto único confirmados, fonte íntegra e materialização autenticada aprovada. Materialização afeta runs/findings/evidências/casos. Decisões afetam `agent_review_cases` e `agent_decision_events`; Aprender grava `spec_field_aliases`, Vincular grava `product_specs` para um único alvo, Ambos reúne os efeitos atomicamente. O caminho documental pode registrar `agent_operator_spec_value_bindings` e `agent_reviews` pelo binder existente.

Aceite individual: Aprender sem vínculo de produto; Vincular sem propagação ou aprendizagem global; Ambos com os dois efeitos ou nenhum; Rejeitar com decisão auditável e zero mudança canônica. Testar replay e conflito contra o outro RPC. As 104 decisões agrupadas são propostas, sem ativação em lote.

Interromper por alvo/FIPE/MY não confirmado, evidência alterada, versão obsoleta, alias global conflitante, autorização inválida ou efeito parcial. Falha deve reverter toda a transação, inclusive o binder. Após commit, desligar gates, preservar auditoria e planejar compensação específica; alias global exige análise dos consumidores antes de qualquer reversão.

## Bloqueadores reais e limites

1. Originais e manifesto protegido indisponíveis nas localizações pesquisadas; integridade e ACLs ainda não atestadas.
2. Aprovação e instalação dos drafts/gates em QA ainda não autorizadas; nenhuma migração ou ativação foi feita.
3. Sessão humana real pelo gateway QA e reconciliação dos findings antigos ainda pendentes.
4. Aceite individual de identidade e verificação oficial de FIPE/MY/produto dependem do operador; bloqueiam B/C, sem necessidade de refazer a implementação.
5. Pacotes/opcionais e egress hospedado continuam pendentes. A cobertura parcial não autoriza propagação integral de specs.

Deploy, merge, alteração em Legacy, job FIPE real, escrita QA/Produção e ativação administrativa permanecem fora da autorização desta recuperação. Dívida global de lint/testes/formatação e o build local EPERM estão registrados acima, sem declaração de validação global verde.
