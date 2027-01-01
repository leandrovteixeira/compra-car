# Sprint 28 — identidade canônica progressiva, QA

Entrega técnica A–E implementada. Homologação operacional completa (F) e inspeção
visual autenticada: **PENDENTES**. Testes revertidos não constituem aceite operacional.

## Etapas e evidências

| Etapa | Resultado técnico | Evidência |
| --- | --- | --- |
| A — MM/MMV | MM independente; 42 MMVs históricos preservados e associados a 17 MMs no backfill; TANK 300 sem versão preservado e excluído dos leitores operacionais MMV | ADR-028, migração 20261227215517 |
| B — serviço | Dedupe compartilhado; aliases confirmados; locks, constraints, idempotência, revalidação transacional e associação atômica | canonical-identity-sql-regression.json; canonical-identity-concurrency.json |
| C — operação | Cadastro, edição e duplicação QA usam o mesmo comando; revisões VINCULAR/CRIAR/REJEITAR; MM pode ser criado antes da versão; evidências recolhidas | 47 testes Web aprovados; inspeção visual PENDENTE |
| D — legado | Reconciliação incremental mantém 34 elegíveis, 27 REVIEW_REQUIRED/7 AWAITING_SOURCE; preserva produto/MY/Specs/preços | preflight e operational-audit JSON |
| E — retomada | Decisão acorda Planner existente; identidade não exige MY confirmado; Spec/Price independentes; lacunas usam documentos semânticos 28G.1 já armazenados | SQL com rollback e regressões de domínio; execução posterior conforme Gate/budget |
| F — QA real | Worker publicado; primeiros polls naturais criaram 6 MMs, inclusive Ora 5, sem criar versão/MY/produto | operational-audit JSON; cadeia completa ainda PENDENTE |

A rotina determinística não chama provedores. Ela limita candidatos antes de ler
documentos: uma lacuna MM, três snapshots, dez veículos; duas execuções/cinco findings/
dez identidades por lote; checkpoints, janelas e backoff. Usa domínios oficiais
aprovados e rótulo comercial literal. Similaridade, powertrain ou MY não comprovam versão.
A revisão humana registra decisão de identidade, sem alegar certificação documental
automática. A primitiva privada é acessada somente por comandos privilegiados com
ator validado. O apply antigo conserva aprovação, fingerprint e prova autorizada.

## Regressões executadas

- Web: 7 arquivos / 47 testes aprovados (autocomplete, debounce/respostas obsoletas,
  contexto atual, três ações, MM sem versão, CREATE/LINK e operações administrativas).
- Core: 4 arquivos / 26 testes aprovados, incluindo limite entre produto/contexto
  e MMV, MY-only, arquivo e MSRP oficial anunciado com condições documentadas.
- Adapter: 4 arquivos / 15 testes aprovados; Worker: 3 arquivos / 16 testes aprovados
  e 2 testes do contrato canônico.
- SQL: modelo antes da versão, versão posterior, aliases, MYs compartilhando MMV,
  criação/link, edição sem mutar MMV compartilhado, contexto obsoleto, idempotência,
  rejeição sem excluir/reabrir, variantes agrupadas, falha com rollback completo,
  preservação das 151 Specs de 1173, Planner e lacuna com fonte inalterada.
  A API de aprovação existente foi executada como service_role.
- Concorrência: duas sessões HTTPS sobrepostas executaram CREATE real serialmente,
  ambas com rollback obrigatório. Probe temporário removido, sem fixture persistida.
- Downstream no Worker realmente publicado: 7 arquivos/28 testes de domínio e
  5 arquivos/24 testes de jobs aprovados (FIPE, MY forward-only/reuso, Specs e Price).
- Typecheck raiz: 9 tarefas aprovadas em ambos os checkouts.
- Build raiz: aprovado em ambos. Build duplicado local foi interrompido e repetido
  em uma única execução final; o resultado válido é identity-final-build3.log.
- Lint focal: aprovado. Lint geral Web: 55 warnings/0 errors; Worker: 7 erros em
  arquivos fora do diff. Format geral: 222 arquivos Web e 404 Worker divergentes.
- Test geral Web: 1126 aprovados/7 falhas (6 falhas conhecidas e um timeout de 5s;
  arquivo do timeout aprovado isoladamente). Worker: 1628 aprovados/11 falhas,
  incluindo timeout. Reexecução isolada sob concorrência de builds teve outros
  timeouts; não é classificada como sucesso. Essas suítes gerais não estão verdes.
- Node local 24.18 diverge do engines 22.x. Deploy Railway utiliza seu ambiente
  configurado e mantém as verificações já existentes, acrescidas dos testes novos.

## Auditoria operacional inicial

Às 21:57 UTC: 376 produtos, 209 ativos, 179 ativos sem vínculo, 34 nas marcas ON;
27 REVIEW_REQUIRED e 7 AWAITING_SOURCE. Há 23 MMs (17 backfill + 6 polls naturais),
42 MMVs, sem versão comercial criada automaticamente nessa observação.
As nove lacunas inspecionadas retornaram AWAITING_SOURCE, zero chamadas de provedor
e próxima janela 28/12 03:00 UTC. Isso demonstra execução real do caminho de MM e
pendência rastreável, não a homologação de uma versão nem a conclusão downstream.

Produto 1173 continua Ora 5 BEV58 MY2027, sem MMV, com 151 Specs e finding ACTIVE.
MM Ora 5 foi reconhecido automaticamente. BEV58 aguarda prova/decisão suficiente;
não foi aprovado nem inventado. A etapa de associação e retomada real FIPE/Price
desse produto permanece PENDENTE.

O snapshot posterior conserva produtos, Specs, preços públicos, MYs canônicos,
mapeamentos FIPE, reservas financeiras, eventos de uso de IA e revisão da política.
Mudanças de checksums em jobs/runs/evidências/fontes/janelas decorrem de operação
natural e recibos determinísticos; catalog_mmvs recebeu model_id no backfill.
Não houve reset do arquivo de 25/12 nem da fila, nem execução manual de job pago.
A sequência de produtos avançou nos testes transacionais (sequências PostgreSQL
não são revertidas); nenhum produto de teste foi persistido.

## Publicação e reversão

Projeto Railway QA ebeddc5e-bb68-4fce-96b3-a43bb9e4d387, único ambiente interno chamado
production (5a264f14-4d5b-465d-a327-32607dcb698e). Não é o projeto de Production.
Supabase QA shfsjyjxmgwnlexmdkcs. Worker 87701bb0 / deployment 66881fa8:
SUCCESS; startup SUPERVISED, Gate ativo, providerAttempts=0, AUTHORIZATION_REQUIRED.
Web eb24f3e3 / deployment 44ae5f89: SUCCESS; health 200, página e API de
identidades sem sessão retornam 307/login; guard revision=696 SUPERVISED.
Recibos: canonical-identity-deployment.json e canonical-identity-post-deployment.json.
Arquivo: 1.925 entradas, checksum 134d32179e1ed3a1d66cf4f8105cf87e preservado.
ACL das rotinas novas verificada; avisos gerais existentes do advisor constam em
canonical-identity-security-audit.json e não foram alterados fora deste escopo.
Nos 24 polls naturais amostrados, duração 3.596–3.879 ms, nenhum job reclamado;
sem AGENT_JOB_CLAIM_FAILED/57014 observado no intervalo consultado. A amostra não
substitui monitoramento de janelas futuras nem prova de conclusão downstream.

Reversão: repinar serviços aos SHAs anteriores (Web 25f17355, Worker e7f74244)
preserva dados; não remover MM/model_id nem eventos criados. A migração é aditiva,
sem down destrutivo. Se necessária contenção, substituir somente funções novas por
implementações sem efeito em migração auditada; não apagar dados/Legacy.
Production, Legacy, política 696, cinco ON, Ford OFF, 4x/dia, budgets, Gate, UNKNOWN
e concorrência global permanecem protegidos.

## Plano de inspeção autenticada — PENDENTE

Executar em https://compra-carqa.up.railway.app, sessão administrativa autorizada:

1. Abrir Cadastro > Identidades. Conferir MM canônico separado de versões e MYs;
   um MM sem versão não deve aparecer como produto completo.
2. Abrir revisão de descoberta MM. Conferir marca/modelo editáveis, versão opcional,
   somente VINCULAR/CRIAR/REJEITAR e fontes recolhidas em Ver evidências.
3. Digitar rapidamente e apagar/restaurar identidade; confirmar que resultados
   anteriores não substituem a última busca. Comparar exato, alias e outra versão;
   produto sem vínculo deve aparecer somente como contexto.
4. Em caso documentalmente válido, VINCULAR um MMV existente. Reabrir cadastro e
   confirmar mesmo produto/MY, Specs/preços preservados e revisão concluída.
5. Em caso válido sem equivalente, CRIAR inline. Repetir busca em outra aba:
   equivalente deve bloquear criação duplicada. Salvar produto deve aplicar vínculo
   e identidade juntos, sem segunda aprovação.
6. REJEITAR uma proposta adequada para rejeição. Conferir produto/modelo preservado;
   reload da mesma evidência não deve reabrir a proposta.
7. Editar versão de produto com MMV compartilhado: conferir nova busca/decisão
   explícita e outro produto/MY mantendo identidade anterior.
8. Abrir 1173: conferir Ora 5 BEV58 MY2027 e 151 Specs. Somente criar/vincular BEV58
   após validar fonte suficiente; não usar o teste rollback como justificativa.
9. Após decisão real, acompanhar próximo poll natural e registrar elegibilidade/
   resultado FIPE, MY forward-only, Spec e Price, ou bloqueio financeiro/de fonte.
   Não disparar job pago manualmente nem inferir MY para concluir a homologação.
10. Repetir drawer/cadastro em viewport móvel e teclado (foco, combobox, mensagens,
    ações e evidências). Registrar URL, horário, identidade, decisão e capturas reais.

Aceite completo depende dos recibos operacionais restantes e dessa inspeção real.
