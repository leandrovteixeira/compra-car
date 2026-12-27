# Validação visual e operacional MMV — execução pelo operador em QA

**Status: PENDENTE. Aceite completo: PENDENTE.**

Este é um roteiro ainda não executado na sessão autenticada. Testes automatizados,
HTML renderizado, recibos de transações revertidas e healthcheck não comprovam os itens
deste roteiro. Não há captura simulada nem evidência visual produzida pelo agente.

## Sessão e registro

Acessar https://compra-carqa.up.railway.app/admin/agents com perfil autorizado e abrir
Revisões. Registrar data/hora, perfil (sem credenciais), navegador, tamanho da janela e
finding/produto usado. Web publicada: commit c7cf1397a1e490c85bf6de4971895bb9a859ae10,
deployment inicial 695c0f2e-8728-4c00-8bb2-afecb6741cca. O recibo da continuação identifica
o deploy posterior com a mensagem de revisão não ativa. Production e Legacy fora deste roteiro.

Repetir a inspeção de layout em desktop e viewport mobile (por exemplo 390 px), verificando
rolagem, campos, mensagens e botões acessíveis dentro do drawer. Guardar capturas reais
ou gravação da própria sessão, sem dados de autenticação. Cada item começa PENDENTE e
só muda para APROVADO após a observação descrita; falhas devem incluir passos de reprodução.

## Casos a executar

| Caso | Execução e resultado esperado | Evidência real a registrar | Estado |
| --- | --- | --- | --- |
| Contexto atual | Abrir produto 1173, finding 43003708-0fac-45e5-8402-6c43d9d916aa. Valor atual GWM Ora 5 BEV58 MY2027; proposta antiga BEV aparece separada e há aviso de contexto alterado. Se o produto tiver mudado desde este roteiro, registrar o estado observado. | Captura do drawer com atual/proposta e identificador do caso. | PENDENTE |
| Duas decisões | Confirmar VINCULAR MMV e CRIAR MMV. Fechar sem salvar e reabrir: continua aguardando. Não há Adiar/Rejeitar neste fluxo nem necessidade de ir ao Cadastro de Modelos. | Captura e presença do caso na fila após reabrir. | PENDENTE |
| Autocomplete | Em caso real com MMV compatível existente, digitar marca/modelo/versão, aguardar sugestões, selecionar com mouse; limpar, repetir com setas/Enter e fechar com Escape. Conferir marca/modelo/versão e foco legível. Ora 03 não pode ser vinculado ao Ora 5. | Gravação das interações e identidade selecionada. | PENDENTE |
| Busca vazia/erro | Buscar texto sem correspondência: mensagem de nenhum resultado. Com DevTools da própria sessão, colocar rede offline ou bloquear somente a consulta MMV: erro de catálogo, sem habilitar CREATE. Restaurar rede e consultar novamente. | Capturas distintas de vazio e erro, sem tokens nos registros. | PENDENTE |
| Dedupe ao editar | Abrir CRIAR MMV e alterar versão comercial; observar consulta após pausa breve. Digitar rapidamente valores diferentes: resposta antiga não pode substituir a última identidade. Alterar campo deve limpar seleção/confirmações dependentes. | Gravação da edição e resultado final da busca. | PENDENTE |
| Exato/alias | Usar caso real com correspondência exata ou alias já confirmado. CREATE fica bloqueado; vínculo exige seleção explícita. Alterar apenas MY não deve exigir outro MMV. | IDs reais do MMV e do alias quando houver, mensagem e botão bloqueado. | PENDENTE |
| Versão distinta | Usar caso real com outra versão do mesmo modelo. Conferir aviso e diferenças; candidato incompatível não é opção diretamente vinculável. Criação distinta exige confirmação e justificativa nas fontes. | Identidades comparadas e mensagem observada. | PENDENTE |
| Formulário inline | Conferir marca/modelo/versão atuais, dados técnicos disponíveis e referências. Editar versão não pode ser tratado como prova documental. Verificar justificativa, evidência e confirmações exigidas. | Captura dos campos e validações antes de salvar. | PENDENTE |
| CREATE real | No 1173 ou outro caso elegível, somente após conferir a identidade nas fontes oficiais, salvar uma única vez. Deve criar e associar no próprio drawer, apresentar recibo e retirar a obrigação resolvida da fila. | Fonte e trecho conferidos, justificativa, finding, produto, MMV e decisionId reais, data/hora. | PENDENTE |
| LINK real | Em outro caso real elegível, selecionar MMV compatível, conferir fonte e salvar VINCULAR MMV. Deve reutilizar o MMV, associar o produto e resolver a obrigação sem criar outro registro. | IDs e recibo persistido da decisão real. | PENDENTE |
| Reenvio/contexto obsoleto | Em decisão real autorizada, observar bloqueio enquanto salva; repetir atualização não deve gerar outra decisão. Em duas abas de um mesmo caso, concluir na primeira e tentar a segunda: deve informar estado já resolvido/alterado sem segunda aplicação. | Recibo original e resposta da segunda tentativa. | PENDENTE |
| Integridade | Após decisão real, conferir produto correto, MY preservado, 151 Specs do 1173 e ausência de MSRP inventado. Encaminhar os IDs do recibo para auditoria de duplicidade canônica, proveniência e checksums. | Capturas de produto e recibo; resultado da auditoria posterior. | PENDENTE |
| Replanejamento operacional | Acompanhar no Flight Control/diagnóstico a próxima avaliação natural da marca. Registrar avaliação FIPE e MY, e elegibilidade ou bloqueio justificado de Spec/Price. Trabalho agendado ou sinal dirty sozinho não comprova execução. | IDs/horários/estados reais do plano, jobs e runs; motivo de eventual bloqueio. | PENDENTE |

Se não houver caso real de alias, duplicidade ou LINK, marcar o item **PENDENTE — sem caso
elegível**. Não criar aliases, evidências ou versões fictícias para apresentar como prova.
Se as fontes não sustentarem BEV58, manter o caso aguardando; não salvar uma confirmação
apenas para concluir o roteiro. Não forçar chamadas pagas ou alterar política/cadência para
produzir resultado: avaliação bloqueada deve registrar seu motivo e manter o aceite em aberto.

## Fechamento do aceite

Retornar para cada caso: APROVADO/FALHOU/PENDENTE, passos, observação, data/hora e IDs dos
recibos ou capturas reais. Após decisões persistidas, concluir auditoria canônica e observar
o replanejamento operacional. Healthcheck, build e regressões podem estar aprovados enquanto
a inspeção e a comprovação operacional permanecem PENDENTES. Não declarar aceite completo
até essas comprovações estarem registradas e as falhas obrigatórias resolvidas.
