# Planner V2 ? pacote de decis?o M4.2B

Atualizacao de distribuicao: a estrategia Git/Dockerfile foi homologada com diagnostico inerte, sem alteracao QA. O [suplemento de preflight](PLANNER_V2_M42B_ARTIFACT_PREFLIGHT.md) registra release 5047ff71, cinco artefatos Railway e rollback com configuracao V1/5 antes de iniciar. Nao e autorizacao de corte; os digests locais e bloqueios GHCR abaixo permanecem como historico.

Estado da tentativa M4.2B autorizada condicionalmente: **NO-GO no preflight de distribuicao remota das imagens**. Nenhuma instalacao, migration, deploy ou CAS realizado. QA permanece V1/1; [recibos e condicao de retomada](PLANNER_V2_M42B_QA.md). O texto de preparacao abaixo preserva o pacote e a sequencia apresentados antes desta autorizacao.

**Prepara??o M4.2A.4 certificada; GO para decis?o, sem autoriza??o nem execu??o de corte.** [Matriz C1?C5 e provas](PLANNER_V2_M42A4_QA.md). A [proposta anterior](PLANNER_V2_M42B_PROPOSAL_BEFORE_M42A4.md) preserva os impedimentos hist?ricos agora encerrados por evid?ncia operacional.

QA continua V1/epoch 1/revision 1, guarda fechada e pol?tica 701. Nenhuma das 17 migrations candidatas ou cinco imagens foi aplicada/publicada. Production e Legacy fora do escopo. Imagens exatas: `4bf9c21c42080ddec88eabc926fcd93369ed74db`; digests no [invent?rio](receipts/planner-v2-m42a4-images.json).

## Conte?do a aprovar

- [C1?C5](receipts/planner-v2-m42a4-contract-matrix.json): nove contratos, 48 outcomes verificados, revis?o humana e reconcilia??o; Watcher integrado e cinco servi?os adicionais.
- [Migrations ordenadas](../../ops/planner-v2/m42a4-migrations.json): quatro pr?-requisitos M43 e 13 M44, hashes e rollback sem exclus?o de dados.
- [CAS administrativo](../../ops/planner-v2/transition.sql) e [asset de guarda OPEN/CLOSE](../../ops/planner-v2/M42B_APPROVAL_REQUIRED_guard.sql): par?metros expl?citos; nenhum servi?o possui permiss?o de gest?o da autoridade.
- [Rollback real](receipts/planner-v2-m42a4-services-rollback.json): mesmos cinco bin?rios com V1/5; Planner V1 real, zero replay financeiro e rejei??o de produtores antigos.
- [CI completo](receipts/planner-v2-m42a4-ci.json), [d?vida de formata??o](receipts/planner-v2-m42a4-format-audit.json), [baseline QA](receipts/planner-v2-m42a4-qa-2250-readonly.json) e [servi?os implantados](receipts/planner-v2-m42a4-qa-services-readonly.json).
- Pacote local em `.local-reports/m42a4/release/`: c?digo, fixtures e evid?ncias separados, manifest por arquivo, `source.patch` e `integration.patch`. Extrair os tr?s arquivos na mesma raiz. Hashes e refer?ncias s?o parte do pacote a aprovar.

## Sequ?ncia somente ap?s nova aprova??o expl?cita

| Etapa | A??o administrativa | Condi??o verific?vel para avan?ar |
| --- | --- | --- |
| 0 | Congelar baseline atualizado; comparar branches/servi?os/pol?tica, finan?as, roots/grants, fronteira, cat?logo e decis?es com o pacote | Sem drift; 16 UNKNOWN contabilizados, sete handoffs OFF e revis?es sem associa??o mantidas com motivo/dono/recupera??o; nenhuma exposi??o apagada |
| 1 | Aplicar as 17 migrations na ordem revisada e instalar os cinco candidatos com pin **V1/1**, mantendo guarda fechada | V1 funciona, reconcilia??o shadow progride, fatos/revis?es autorizados permanecem dispon?veis; zero execu??o V2 |
| 2 | CAS administrativo **V1/1/rev1 ? DRAINING/2/rev2**; configurar explicitamente os servi?os para a fase de drenagem | Novas admiss?es/claims operacionais bloqueados; fatos autorizados preservados; execu??es anteriores s? podem fazer settlement com autoriza??o/lease exatos |
| 3 | Aguardar drain; reconciliar checkpoints conhecidos e a fronteira, sem repetir sends ou zerar UNKNOWN | CAS recusa trabalho vivo, PENDING e autoriza??es sem disposi??o. Fronteira atual reconciliada; novas altera??es permanecem dur?veis |
| 4 | Aplicar a mudan?a de guarda separadamente aprovada, usando o asset OPEN com refer?ncia de aprova??o, **epoch/revision 2** e hash esperado; preparar pins **V2/3** | Asset recusa role/epoch/hash incorretos. A guarda ainda nega materializa??o enquanto autoridade for DRAINING |
| 5 | CAS **DRAINING/2/rev2 ? V2/3/rev3**; iniciar os cinco servi?os com pins expl?citos **V2/3** | Um ?nico controlador do ledger; nenhuma cria??o de job V1 n?o vinculado, nenhum claim V2 chama Planner V1; financeiro preservado |
| 6 | Observar uma janela natural completa e a pr?xima fronteira de or?amento/dia, sem calls pagas artificiais | Eleg?veis/processados/outcomes/cobertura/revis?es/bloqueios e pr?xima recupera??o por marca; reservas e custo medido, sem falsa satisfa??o |
| 7 | Aceitar ou abortar mediante recibos | Crit?rios C1?C5 e integridade preservados; nenhuma lacuna operacional ?rf? |

Os valores partem de V1/1/rev1 e foram ensaiados em isolamento. Se o baseline mudar, **abortar o procedimento e revisar os pins/valores esperados**; n?o consultar e adotar automaticamente outro epoch. A troca de configura??o n?o substitui CAS.

Os assets s?o insumos administrativos preparados para a release aprovada, n?o migrations automaticamente aplicadas por esta entrega. A futura mudan?a da guarda deve ter aprova??o e registro de release/migration pr?prios. Exemplo do contrato execut?vel, **n?o executado em QA**:

```text
psql <conex?o administrativa QA autorizada> -v expected_authority=V1 -v expected_epoch=1 -v expected_revision=1 -v next_authority=DRAINING -v reason=<refer?ncia-aprovada> -f ops/planner-v2/transition.sql
psql <conex?o administrativa QA autorizada> -v approval_reference=<refer?ncia-aprovada> -v guard_action=OPEN -v expected_epoch=2 -v expected_revision=2 -v expected_guard_hash=<hash-revisado-da-guarda-fechada> -f ops/planner-v2/M42B_APPROVAL_REQUIRED_guard.sql
```

N?o incluir conex?o/chave em Git, log ou manifest. O asset s? muda a guarda sob DRAINING; CAS, drain e deployment s?o passos separados e audit?veis. A valida??o de epoch da guarda, Gate/preflight/reserva/send/settlement e revis?o/publica??o continuam nos contratos existentes.

## Aborto e rollback execut?vel

Abortar por diverg?ncia financeira/integridade, produtor antigo admitido, send/work/publica??o duplicados, evento perdido, falsa satisfa??o, identidade/MY aplicado sem evid?ncia, revis?o sem decis?o segura, falta de recupera??o ou claim/57014 recorrente. Pausar despacho pela autoridade; n?o alterar pol?tica 701 para facilitar o ensaio.

1. CAS **V2/3/rev3 ? DRAINING/4/rev4**, com motivo e expectativa expl?citos.
2. Completar settlement dos trabalhos anteriores pelos recibos exatos; manter UNKNOWN e todo hist?rico. Nenhuma chamada paga de replay.
3. Usar o asset **CLOSE**, sob DRAINING/4/rev4 e hash esperado da guarda aberta, com refer?ncia de aprova??o.
4. CAS **DRAINING/4/rev4 ? V1/5/rev5**. Iniciar os cinco **mesmos candidatos certificados**, configurados explicitamente V1/5. V1/1 e V2/3 continuam obsoletos.
5. Confirmar fatos manuais/intake, registro/claim/outcome V1, reconcilia??o, finan?as e hashes; reter todas as migrations, ledger, outbox, bindings, evid?ncias, decis?es e reservas.

N?o usar a imagem antiga V1/1 como rollback, reduzir epoch, restaurar dumps, ativar handoffs ou Generation Classifier, publicar MSRP incerto ou inventar associa??es. O financeiro continua contando UNKNOWN pelo valor reservado at? reconcilia??o comprovada.

## Limites e decis?o

Transportes de fabricante/Parallelum/OpenAI foram simulados em rede interna nos ensaios; processos, adapters, SQL, pap?is, Gate, reservas e settlement foram reais. Houve zero chamada paga externa e nenhuma muta??o QA. A janela natural V2 s? poder? ser observada depois de nova aprova??o; a baseline V1 natural foi acompanhada somente por leitura.

A d?vida hist?rica ? de 362 arquivos, com regra ativa e sem novos failures; n?o declarar `format:check` verde. O limite expl?cito de 2.000 bindings do leitor requer bloqueio/planejamento de capacidade antes de ser atingido; n?o h? truncamento silencioso. Drift, perda de compatibilidade ou um passivo sem disposi??o verific?vel restabelece NO-GO antes do CAS.

**Decis?o solicit?vel com este pacote:** autorizar ou rejeitar a execu??o da sequ?ncia M4.2B. Esta entrega para antes de DRAINING/cutover/publica??o em QA.
