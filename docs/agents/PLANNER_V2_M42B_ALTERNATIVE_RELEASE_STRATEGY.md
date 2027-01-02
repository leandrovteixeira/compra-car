# M4.2B - Alternative release strategy: Git/build Railway

**Recomendacao: homologar novos artefatos construidos no Railway a partir de release Git congelada, com Dockerfile controlado por servico.** O fluxo Git ja existe no Hobby; homologacao dos novos artefatos ainda PENDENTE. M4.2B continua NO-GO. Esta entrega e investigacao, sem autorizacao de build/deploy ou corte.

## Evidencia atual

O [recibo somente leitura](receipts/planner-v2-m42b-git-build-readonly.json) contem as cinco configuracoes, comandos, branches, deployment IDs e inventario de crons/replicas. Projeto Compra Car QA: `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`, ambiente `5a264f14-4d5b-465d-a327-32607dcb698e`. O nome interno do ambiente e `production`; nao e o projeto Production. Todos os servicos estao live, ultimo deployment SUCCESS, sem staged changes. Isso comprova integracao Git existente, nao certificacao V2.

O GET GitHub do commit candidato `4bf9c21c42080ddec88eabc926fcd93369ed74db` retornou **HTTP 422: No commit found for SHA** no repositorio `leandrovteixeira/compra-car`. O SHA existe localmente; disponibilizacao remota da release esta PENDENTE. Nenhum push realizado. Metadados `source.commitSha` da configuracao Railway nao foram tratados como prova do SHA executado pelo deployment.

## Comparacao

| Aspecto | Imagens locais | Railway Railpack atual | Git + Dockerfile recomendado |
| --- | --- | --- | --- |
| Fonte | SHA 4bf9c21c e contexto git archive registrados | Cinco branches distintas | Release revisada, SHA/tree congelados |
| Receita | Base Node por digest; pnpm 10.34.5; frozen lockfile | Deteccao do builder e comandos historicos | Mesma base/lockfile e receitas por servico auditadas |
| Identidade | Digests locais certificados em isolamento | Deployment e origem configurada | Novos build/deployment IDs, SHA, hashes de arquivos/receita, runtime e recibos |
| Distribuicao | GHCR privado bloqueado no Hobby | GitHub ja utilizado | Build Railway sem registry privado/PAT packages/upgrade |
| Certificacao | M4.2A.4 nao certifica build remoto novo | Nao certifica V2 automaticamente | Reexecutar provas com os novos artefatos |
| Rollback | Mesmos binarios com V1/5 | Restore pode recuperar variaveis antigas | Artefatos Railway e retorno V1/5 comprovados |

Nao exigir igualdade de digest entre builds diferentes. Exigir identidade rastreavel e certificacao operacional efetiva. Mesmo SHA com rebuild posterior e outro artefato: verificar novamente. Preservar as cinco imagens locais como baseline.

Railway suporta Dockerfile no repositorio e caminho customizado por servico. [Dockerfiles Railway](https://docs.railway.com/builds/dockerfiles). Railpack continua alternativa, mas exige homologar tambem versao de builder, instalacao e pacotes de sistema; nao e a recomendacao principal.

## Receita e configuracao por servico

O Dockerfile atual `ops/planner-v2/Dockerfile` termina em **ai-worker**. Sem selecao de target, nao serve indistintamente aos cinco servicos. Um seletor de target nao foi confirmado no contrato consultado. Propor cinco Dockerfiles de entrada derivados mecanicamente do bloco runtime original mais o bloco final escolhido. Revisar hashes/diff e preservar as exclusoes de Dockerfile.dockerignore para cada entrada. Nenhuma receita foi alterada agora. Um seletor de target comprovado no contrato efetivo pode substituir a derivacao apos teste positivo.

Root de build: raiz do monorepo. Base Node por digest, pnpm e lockfile fixos; provar ausencia de Legacy, .env, caches locais e recibos na imagem. O ARG SOURCE_SHA atual admite UNPINNED_LOCAL_BUILD: a homologacao deve exigir SHA real conferido contra deployment e arquivos, sem confiar apenas em labels. Nao usar secrets operacionais no build, testes ou ARG. Parametros publicos de Next devem ser identificados e registrados separadamente.

Todos observados com uma replica em sfo, sem volumes. Preservar dominios, networking e secrets. Matriz de entradas candidatas:

| Servico / branch ativa | CMD e cwd candidatos | Preservacao e diferencas a homologar |
| --- | --- | --- |
| Web / fix/qa-resolved-mmv-inbox | pnpm --filter @compra-car/web start; /app | Sem cron; /api/health; porta Railway; ativo tem wrapper s28c-flight-policy-startup.mjs com hash historico |
| Worker / fix/s28-canonical-identity-worker | pnpm exec tsx agent-job-worker.ts; /app/scripts/agents | Sem cron; overlap 0; ativo tem s28-price-worker-startup.ts; preservar controlador unico e protecoes |
| Scheduler / fix/s28g-watcher-scheduler | pnpm exec tsx watcher-scheduler-cli.ts; /app/scripts/agents | Cron */5 * * * *, NEVER; preservar explicitamente WATCHER_SCHEDULER_CONTRACT=RECOVERY_V1 |
| Consumer / sprint-24-watcher-local | pnpm exec tsx watcher-schedule-consumer-cli.ts --once; /app/scripts/agents | Cron */5 * * * *, NEVER; fatos autorizados e fencing sem jobs V1 soltos sob V2 |
| AI Worker / qa/s28-global-ai-gate-watcher-reconciled | pnpm exec tsx watcher-ai-automation-cli.ts --once; /app/scripts/agents | Sem cron, NEVER, OFF; candidato sai PAUSED; ativo tem preflight inline com SHA fixo e idle loop |

Nao herdar ou remover wrappers silenciosamente: comparar protecoes e bootstrap candidato. Scheduler injeta RECOVERY_V1 no comando ativo, mas o CMD simples nao o faz; sem variavel, o arquivo tem fallback de piloto. Certificar perfil com RECOVERY_V1 e caminho/RPC real, nao apenas fixture financeira. AI deve continuar OFF, sem novo cron; homologar lifecycle PAUSED/saida sem interpretar ausencia de trabalho como falha nem ativar IA legada. Watcher pago permanece no Worker integrado/Gate.

Polling de cinco minutos nao substitui quatro janelas/dia. Politica 701, Watcher ON/autoRun OFF e Generation Classifier OFF preservados. Valores secretos nao foram lidos; nomes de variaveis nao comprovam configuracao efetiva de pins.

## Identidade e pins explicitos

Manifest futuro por servico: repository/release SHA/tree; SHA baseline local; diff de embalagem; hashes Dockerfile/ignore/lockfile e arquivos executados; base/plataforma; Node/pnpm; build log/ID e deployment ID; hash bundle Web; CMD/cwd; configuracao resolvida sem valores secretos; referencias opacas/versionadas de secrets; authority/epoch e recibos. Registrar ID/digest da imagem Railway se exposto; caso contrario, declarar limitacao e comprovar identidade por deployment e arquivos/runtime. Nao inventar URI externa ou digest.

Perfis literais propostos: **V1/1, DRAINING/2, V2/3, DRAINING/4, V1/5**, sempre BOOTSY_PLANNER_REQUIRE_EXPLICIT=true, BOOTSY_PLANNER_AUTHORITY e BOOTSY_PLANNER_EPOCH explicitos. Nenhum processo deve consultar/adotar automaticamente epoch corrente. Se baseline mudar, revisar plano, nao adaptar pins automaticamente.

Release futura deve ficar em branch nova/protegida, sem push nas cinco branches ativas. Confirmar gatilhos antes de publicar fonte; Wait for CI e auxiliar e tem conclusoes de workflow que nao bloqueiam. [Autodeploys GitHub](https://docs.railway.com/deployments/github-autodeploys). SHA de commit derivado e o novo SHA real, nao a label da baseline.

Nao introduzir IaC de projeto inteiro nesta investigacao: o contrato pode assumir gestao das variaveis existentes. Futuro diff deve preservar secrets explicitamente, sem pre-deploy automatico de migrations. [Referencia IaC](https://docs.railway.com/infrastructure-as-code/reference).

## Rollback V1/5

Rollback nativo restaura imagem, configuracoes e variaveis do deployment antigo. **Nao restaurar V1/1 e depois editar para V1/5**: haveria inicio com pin obsoleto. Imagens removidas no Hobby ficam retidas por 72h; depois, redeploy reconstrui com origem/variaveis antigas. [Retencao Railway](https://docs.railway.com/pricing/plans#image-retention-policy).

Antes de GO, demonstrar uma rota segura em isolamento:

1. Reutilizar imagem certificada do deployment com pins V1/5 antes de qualquer inicio, se o contrato real da plataforma permitir. Nao presumir suporte ou identidade pela documentacao generica de rollback.
2. Se isso nao existir, preparar antecipadamente artefatos/deployments de rollback a partir da mesma release/receitas, com V1/5, certificando separadamente sua reativacao e disponibilidade. Podem ser builds distintos; nao presumir os mesmos binarios por terem o mesmo SHA. Nunca instanciar produtores V1/5 no QA V1/1.

Se nenhuma rota for comprovada, manter NO-GO. Fonte arquivada e recuperacao de desastre, nao prova de rollback rapido. Medir restauracao dos cinco servicos e limitar a janela de corte/observacao a retencao com margem; disponibilidade expirada exige renovacao/recertificacao antes do corte. O ensaio inclui CAS/drain/settlement/fechamento de guarda/retorno em epoch novo. Provar rejeicao de produtores antigos durante overlap. Nao restaurar banco, reduzir epoch, liberar UNKNOWN ou repetir send.

## Homologacao proposta: futura autorizacao separada

1. **Offline:** preparar receitas/manifest e revisar diff, branches e gatilhos; publicar fonte apenas quando autorizado. CI completo lint, typecheck, test, format:check e build; separar divida historica de formatacao, sem desativar regra.
2. **Railway isolado:** cinco servicos com contratos/roles reais, sem keys ou conexoes QA operacionais nem egress pago. Confirmar Dockerfile usado, SHA/runtime/arquivos/CMD/porta e perfis. Git/Railway normalmente constroem e implantam: nao tratar build como acao sem deploy. Nenhuma execucao dessa fase esta autorizada por esta investigacao.
3. **Operacao:** nove contratos pelos adapters e mesmo Worker com PostgREST/roles isoladas; FactChange ate outcome/reconciliacao; MM/MMV sem produto, cinco marcas, FIPE/MY independentes, Web manual/revisoes, Scheduler/Consumer positivos, AI OFF. Cobertura comprovada, nao apenas COMPLETED.
4. **Financeiro/recuperacao:** concorrencia de dois Workers, fencing, crash claim/reserva/send/settlement, UNKNOWN, retry/next_ready/cancelamento, dedupe/replay, ACLs e preflight 8s. Provider simulado so no isolamento; nenhuma chamada paga artificial.
5. **Rollback na plataforma:** ciclo isolado V1/1 -> DRAINING/2 -> V2/3 -> DRAINING/4 -> V1/5 com os artefatos Railway, settlement/fatos preservados, cinco deployment IDs de retorno e prova de pins antes de inicio. Medir downtime e disponibilidade.
6. **Decisao:** entregar recibos, matriz servico/artefato/epoch, custos medidos, rollback executavel e diffs de config. So entao reapresentar preflight M4.2B. Janela natural completa e fronteira de budget continuam criterio posterior ao corte autorizado.

## Custo e riscos

Incremento fixo de plano: **USD 0**. Hobby permanece USD 5/mes com USD 5 de uso incluido. Builds de servicos gratuitos segundo a documentacao atual; containers de homologacao/runtime sao cobrados por uso. Referencia: RAM USD 10/GB-mes, CPU USD 20/vCPU-mes, egress USD 0.05/GB. [Precos Railway](https://docs.railway.com/pricing/plans#resource-usage-pricing).

Exemplo ilustrativo: cinco containers por uma hora, cada um com 0.5 GB e media 0.1 vCPU, aproximadamente USD 0.04854 em RAM/CPU pelas tarifas por minuto publicadas. Egress e banco de teste somam separadamente; uso real de Next/Worker pode ser maior. Medir antes, definir teto aprovado e prazo de desligamento do isolamento. Nao ha custo GHCR/PAT packages nesta rota. Budget IA permanece independente e inalterado.

Riscos: target/CMD errado, wrappers/fallbacks herdados, fonte nao publicada, branch mutavel, drift de dependencias/base/cache, secrets no build, configuracao de bundle, concorrencia durante deploy, restore com epoch antigo, retencao curta e lifecycle AI diferente. Gates acima tratam cada risco. **PENDENTE:** permissoes futuras de push/config, custo/tempo medidos, reuso de imagem com novos pins e rollback efetivamente disponivel. Nenhum destes itens e PASS operacional.

## Resultado e limites desta entrega

Git/build e recomendado para homologacao no Hobby; cutover continua NO-GO. Somente leituras Railway/GitHub e documentacao local: nenhum build, push, publicacao, source/plan/token/config change, deploy, migration, CAS ou DRAINING. QA permanece V1/epoch 1. Nao houve nova leitura SQL; politica/financeiro referenciam a [ultima baseline](receipts/planner-v2-m42b0-qa-readonly.json), sem alegacao de auditoria nova do banco. Production e Legacy intocados.

Validacao documental: JSON, links locais e diff Git. Suite de aplicacao nao reexecutada, pois nenhum codigo/runtime foi alterado. Os testes operacionais descritos sao plano futuro, nao execucoes desta entrega.
