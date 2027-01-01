# Planner V2 — M4.2A.4: integração operacional

Prova intermedi?ria M4.2A.4 (n?o ? aceite final): os oito contratos de jobs e a revis?o humana executaram no mesmo Worker/PostgREST isolado, com outcomes verificados e FIPE nas cinco marcas. A revis?o MY revelou ?ndice factual dependente do tick V1: candidata 13 extrai o mesmo validador limitado a quatro alvos, preserva o wrapper V1 e integra a atualiza??o de metadados ? reconcilia??o shadow. Nenhum job produtor legado ? chamado. Rejei??o pelo reposit?rio Web e decis?o retida foram observadas. CI completo anterior ? ?ltima mudan?a: 3.979 PASS/19 skips hist?ricos; repetir ap?s consolida??o. As imagens finais e o ensaio completo de epochs ainda n?o est?o certificados. QA somente SELECT, V1/1 e pol?tica 701.

Atualiza??o operacional M4.2A.4: doze migrations candidatas, nenhuma aplicada em QA. Ensaios reais identificaram o guard futuro incompat?vel com transa??es somente leitura, cart?es de identidade fora do escopo, contexto FIPE sem revis?o sem?ntica e igualdade literal de marca. Corre??es locais preservam a guarda QA fechada, integridade, ACLs e controles financeiros. SQL isolado validou oito escopos can?nicos, sete cart?es, tr?s verifica??es de contexto e sete compara??es de marca. Os nove contratos e imagens finais continuam N?O certificados; M4.2B permanece NO-GO.

Atualiza??o operacional M4.2A.4: doze migrations candidatas, nenhuma aplicada em QA. Ensaios reais identificaram o guard futuro incompat?vel com transa??es somente leitura, cart?es de identidade fora do escopo, contexto FIPE sem revis?o sem?ntica e igualdade literal de marca. Corre??es locais preservam a guarda QA fechada, integridade, ACLs e controles financeiros. SQL isolado validou oito escopos can?nicos, sete cart?es, tr?s verifica??es de contexto e sete compara??es de marca. Os nove contratos e imagens finais continuam N?O certificados; M4.2B permanece NO-GO.

**NO-GO para M4.2B.** As provas operacionais abaixo são parciais; o marco ainda não fecha todos os critérios de aceite. Nenhum resultado SQL ou de CI substitui a execução dos nove contratos nos binários finais e a homologação completa do rollback.

QA permanece V1/epoch 1/revision 1. As cinco migrations novas são candidatas locais, não aplicadas no QA. Guarda operacional fechada; nenhuma publicação, troca de autoridade, reserva ou send V2 no QA. Production e Legacy preservados.

Referências: [M4.2A.3](PLANNER_V2_M42A3_QA.md), [proposta M4.2B](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md), [arquitetura](../architecture/PLANNER_V2_ARCHITECTURE.md).

## Matriz operacional

| Critério | Evidência já obtida | Condição ainda a certificar |
| --- | --- | --- |
| C1 controlador — NO-GO | Doze jobs Price/Spec em MM sem produto/MY nas cinco marcas, admitidos e executados por dois processos do Worker existente via PostgREST; outcomes SOURCE_UNAVAILABLE, sem cobertura falsa, reconciliados em WAITING_EVIDENCE. Watcher integrado passou por reserva, Gate, send único, checkpoint e settlement no mesmo Worker. | Execução dos demais contratos nativos nos binários finais. Os 40 casos SQL não substituem essa prova. |
| C2 reconciliação | Interrupção real de ambos os processos durante STAGING, lease vencido por relógio de teste explícito, retomada e convergência. QA natural: 41 eventos pendentes no início, zero na leitura posterior, sem divergência. | Snapshot operacional do ensaio é estrutural e declarado; validar universo completo com os candidatos finais. |
| C3 serviços e fatos — PARCIAL | Web Next real com GoTrue e TLS interno: criação de MM, replay e FactChange único. Scheduler real enfileira uma janela controlada, replay não duplica; Consumer real ingere RSS e persiste revisão com ACLs observadas. AI legado permanece PAUSED e rejeita ativação. Fato manual FIPE persiste sob DRAINING sem job. | A ação HTTP demonstrada é cadastro MM; o server action FIPE e todas as classes de decisão/publicação não receberam prova HTTP completa. A janela é controlada, não natural de QA. |
| C4 rollback | CAS privado administrativo real: quatro transições isoladas até V1/epoch 5, CAS obsoleto rejeitado, service_role/authenticated/anon sem permissão. | Certificar cinco imagens finais e retorno funcional V1 nos cinco serviços, sem stubs de planejamento. |
| C5 CI — PASS funcional, dívida aceita | 3.966 testes passaram, 19 skips históricos preservados; lint, typecheck e build passaram. SQL completo com cinco migrations candidatas passou em banco descartável. | `format:check` continua com exit 1: exatamente os mesmos 362 arquivos históricos, sem acréscimos e sem alterações nesses arquivos. Regra e ignores intactos. |

## Causas raiz e correções compartilhadas

O ensaio nativo seguinte executou Brand pelo Worker real: admissão automática, reserva, send único, settlement e NO_MATCH; o leitor reconheceu INSUFFICIENT_EVIDENCE com proveniência financeira, sem cobertura satisfeita. O recibo [progresso nativo](receipts/planner-v2-m42a4-native-runtime-progress.json) permanece explicitamente não certificado para o conjunto dos nove contratos.

Esse ensaio revelou duas causas adicionais: uma recusa canônica FIPE na preparação não era persistida e o mesmo alvo era selecionado repetidamente; além disso, IDLE fazia o controlador aguardar cinco minutos mesmo com frame SQL concluído e atual. A sétima migration persiste somente recusas enumeradas de preparação, antes do preflight, com recuperação e replay idempotente. Erros de integridade, autoridade e infraestrutura continuam propagando. O adapter pode reutilizar IDLE; a fábrica mantém a verificação de frame, epoch, fatos e finanças. O teste SQL comprova zero jobs/reservas, nova avaliação após fatos alterados e propagação de erro de integridade.

A oitava migration alinha a inspeção nativa ao proprietário MMV já adotado pelo ledger. A compatibilidade de Price/Spec pagos só é anunciada com ponte canônica única e prova atual do pedido limitado. Não muda contratos financeiros, permissões antigas ou validações de aplicação. Oito escopos dos quatro produtos reais congelados foram verificados em isolamento; 19 testes dos adapters passaram, inclusive identidade/MY incompletos, prova adulterada, UNKNOWN e dedupe de evidência paga. A execução integral com o novo candidato continua pendente.

Atualização da integração final: o retorno funcional dos cinco serviços foi exercitado em V1/epoch 4, após settlement durante DRAINING/epoch 3, exclusivamente no banco descartável. Os recibos [serviços](receipts/planner-v2-m42a4-services-rollback.json) e [Worker](receipts/planner-v2-m42a4-worker-rollback.json) incluem rejeição dos pins obsoletos. Isso não certifica versões posteriores dos candidatos nem fecha a execução dos nove contratos nativos.

A sexta migration candidata corrige a leitura do resultado atual: o trigger fechava o lease antes de o callback nativo anexar seu resultado ao run. O snapshot passa a correlacionar run, escopo, reserva liquidada, evidência de custo e send único antes de classificar o outcome. COMPLETED continua sem provar cobertura. UNKNOWN tem precedência. Um bloqueio LEGACY_PAID_NO_REPLAY só é retirado quando todos os jobs pagos responsáveis têm binding V2 exato; qualquer execução paga V1 sem vínculo mantém a proteção. Nove casos SQL e nove testes do adapter passaram; o ensaio nativo completo permanece pendente.

O primeiro ensaio nativo falhou ao executar o teste de candidato sintético depois de restaurar o produtor real: o produtor corretamente não reconheceu aquele candidato de fixture. A asserção original é preservada antes da restauração, e o novo ensaio testa separadamente os produtores e leitores MVCC reais. Nenhuma falha foi convertida em PASS nem removida da rastreabilidade.

O seletor e a fábrica usavam condições diferentes para retry. Agora compartilham `can_retry_admission`: cancelamento comprovado não consome tentativa de execução; leases reais limitam retries. Reserva, autorização ou send ALLOWED impedem replay. UNKNOWN nunca é convertido em zero. A reconciliação de admissões usa cursor durável, limitado a quatro alvos, e não fica presa aos mesmos primeiros jobs.

Negativas de admissão são fatos duráveis privados com versão de política, epoch, revisões de fatos/evidências e recuperação. A mesma negativa retorna o mesmo recibo sem repetir preflight em loop. Após deadline, nova evidência ou nova política, a admissão exige novo preflight. Nenhuma negativa cria job, reserva ou tentativa de execução. Um job QUEUED não oculta bloqueios atuais da obrigação.

O builder pago rejeitava DISPATCHED, embora o claim precisasse revalidar a admissão já vinculada. A validação compartilhada aceita somente READY ou o binding DISPATCHED exato e imutável. A inspeção limitada de evidências, perdida na substituição do consumidor epoch-aware anterior, volta a ocorrer no consumidor existente; não há segundo Planner ou fila operacional.

PENDING com lease RUNNING exato continua sendo exposição corrente. PENDING sem lease válido é incerteza; UNKNOWN permanece incerteza em qualquer situação. O preflight financeiro original e o timeout de oito segundos são preservados.

Intervenção manual grava intenção e FactChange na mesma transação. Sob V1, usa a entrega compatível existente, com retry limitado pelo Planejador V1. Sob V2/DRAINING, retorna requestId estável, sem criar job V1 não vinculado. A UI existente continua consultando o mesmo pedido, sem nova etapa visível. Dados fornecidos pelo operador não viram comprovação oficial automática.

Watcher usa a mesma fila, Worker, Gate, budget e financeiro. Cinco escopos estáveis por marca evitam crescimento ilimitado por artigo. Evidência de notícia é SECONDARY e somente autoriza investigação; nunca comprova produto, preço, versão ou MY. A configuração ON/autoRun OFF/4x depende do contrato de janela existente. Generation Classifier e handoffs permanecem desabilitados.

O contrato PRODUCT ativo já estava corrigido pela M4.1 (`is_active`); não é reaplicado como hotfix novo.

Outro bloqueio compartilhado estava na seleção de capability: a investigação genérica ZERO_PROVIDER ganhava prioridade, enquanto o inspetor examinava apenas obrigações já pagas. Price/Spec podiam permanecer no caminho genérico mesmo havendo capacidade nativa. A quinta migration permite inspeção limitada de um escopo canônico antes da seleção; o adapter só prefere o executor nativo pago quando existe prova oficial atual, com capability, facts revision e request hash exatos. Spec usa a classe financeira do contrato registrado, sem ser tratado como gratuito por um adapter antigo. Essa prova autoriza investigação, nunca aplicação ou publicação. Sem prova atual, a pesquisa genérica continua disponível. O teste SQL do handoff usa candidato explícito de fixture e não certifica o extrator nativo completo.

A prova HTTP com GoTrue real encontrou outra causa raiz compartilhada: `createAdminUserSupabaseClient` criava um cliente sem o fencing usado no cliente operacional. Auth, profile, grant e leitura de produtos retornaram 200; o cadastro falhou com `PLANNER_AUTHORITY_STALE`. O cliente administrativo agora reutiliza `createLegacySupabaseClient`, mantendo a validação administrativa e o pin explícito imutável, sem consulta/adaptação do epoch. As imagens 742e3102 anteriores a essa correção não estão homologadas para corte nem rollback do Web.

## Provas e limites

- [Worker, crash e Watcher integrado](receipts/planner-v2-m42a4-runtime.json): PostgreSQL 17 e PostgREST 14.14 em rede Docker interna; sem conexão ao QA. Os conectores e a agenda são fixtures explícitas.
- O provedor HTTP local retorna uso simulado de 100 tokens de entrada e 20 de saída. O settlement de US$ 0,000072 é registro isolado de simulação, não gasto real com OpenAI. Reserva máxima, request hash e send único são verificados pelo fluxo real.
- [Quarenta casos transacionais](receipts/planner-v2-m42a4-execution-postgres.json): corpos financeiros reais, origem/usage declarados como fixtures; rollback por caso. Não certificam sozinhos todos os executores.
- [Retry e cancelamento](receipts/planner-v2-m42a4-recovery.json), [CAS](receipts/planner-v2-m42a4-cas.json), [entrada manual](receipts/planner-v2-m42a4-manual.json), [Watcher](receipts/planner-v2-m42a4-watcher.json).
- [Auditoria somente leitura no QA](receipts/planner-v2-m42a4-qa-readonly.json): política, autoridade, catálogo e hash financeiro iguais ao início da M4.2A.4; 16 UNKNOWN, zero bindings/leases/dispatch receipts V2. O Worker implantado continua bf2d805e; candidato local não foi publicado.
- [Leitura final de QA às 17:58:55 UTC](receipts/planner-v2-m42a4-qa-final-readonly.json): zero eventos pendentes, zero drift de projeção/roots, 598 obrigações shadow, 88 reservas históricas e 16 UNKNOWN. Mesmos hashes financeiros, de política e produtos do início deste marco. Ciclos contínuos do Worker V1 estão registrados no recibo.
- [CI e logs completos](receipts/planner-v2-m42a4-ci.json) e [dívida de formatação por arquivo/hash](receipts/planner-v2-m42a4-format-audit.json). Logs são preservados no pacote de evidências, não apenas referenciados por arquivos temporários.

## Pacote e implantação condicionada

`ops/planner-v2/Dockerfile` prepara os cinco entrypoints existentes com Node 22 fixado por digest. `SOURCE_SHA` identifica o código; o epoch sempre vem de configuração explícita, sem descoberta/adaptação automática. O AI Worker legado continua somente compatibilidade PAUSED.

`ops/planner-v2/package-release.mjs` gera dois arquivos locais separados: código/migrations e evidências históricas. O manifesto mantém caminho original, tamanho e SHA-256 de cada arquivo. Nenhuma evidência é removida do Git e Legacy não entra nos arquivos.

Ordem futura, somente após aprovação de publicação: migrations candidatas sob V1 e guarda fechada, depois cinco serviços V1/epoch 1; confirmar reconciliação shadow e ausência de materialização V2. O novo RPC de registro exige essa ordem. M4.2B é aprovação separada. Não abrir a guarda como parte da instalação dessas migrations.

O comando administrativo `ops/planner-v2/transition.sql` exige autoridade, epoch e revisão esperados, próximo estado e motivo. Não calcula nem adota epoch corrente. A instalação do overload CAS não muda a autoridade e não abre a guarda.

## Formatação

O pedido M4.2A.4 aceita documentar a dívida histórica sem desativar a regra. O check global deve continuar registrado como falha quando houver arquivos históricos pendentes. Arquivos novos/alterados deste marco devem passar individualmente. Não expandir `.prettierignore`, pular testes ou reformatar grandes snapshots para esconder a dívida.
