# Flight Control 28C — edição operacional

## Contrato

A migração local 20261211160000 define qa_s28_edit_flight_policy sobre o histórico imutável da 28A. O backend fornece o ID da sessão Admin/Master. O RPC verifica perfil ativo, autorização por papel, revisão esperada, justificativa de 8–500 caracteres, campos admitidos e envelope financeiro. A revisão é gravada sob o mesmo lock de qa_budget_policy usado pela admissão e pelos escritores 28A. O formulário exige confirmação e a resposta recarrega a revisão efetiva.

O toggle de habilitação deriva de mode. Desligado seleciona DISABLED e ligado seleciona SHADOW. paused é independente e tem precedência no cálculo do gate. DISABLED retorna OFF mesmo com paused=false. SHADOW sem pausa retorna SHADOW, que o transporte rejeita. qa_budget_policy.enabled continua sendo a trava separada do piloto financeiro. O RPC exige essa trava em false e permite editar somente revisões DISABLED/SHADOW. SUPERVISED e AUTONOMOUS permanecem fora deste contrato.

Os valores vigentes de referência são US$ 100/mês, US$ 3/dia e US$ 1/dia por agente, três slots globais e um por marca. A migração não muda a revisão vigente. A constraint qa_execution_policy_revisions_admin_envelope_check substitui os máximos fixos iniciais por limites administrativos de US$ 2.000/mês, US$ 60/dia, US$ 20/dia por agente e seis slots globais. São tetos candidatos conservadores escolhidos nesta revisão, sujeitos à aprovação operacional. O banco exige valores positivos com até seis casas decimais no RPC, agente ≤ dia ≤ mês, slots inteiros e um slot por marca. A escala visual permanece independente, amplia com a entrada e usa a contagem observada de tipos elegíveis quando disponível. O startup valida identidade, flags, modo, pausa, consistência e forma da revisão, confiando no envelope imposto pela tabela.

## Consumo e segurança

O save insere apenas uma revisão. Preserva profiles, slots por marca, reservas e o latch financeiro, sem enqueue ou alteração de autorizações. O dispatcher pago existente consulta qa_s28_admit_job, que lê a revisão mais recente no caminho 28A efetivamente ativado. A suíte transacional copia os valores gravados para uma ativação exclusivamente sintética, usa a admissão real e isola cada limite, com rollback. O teste também confirma OFF depois de editar apenas orçamento. Na prova com US$ 2 e US$ 3, a mesma solicitação sintética é bloqueada com US$ 2 e cabe com US$ 3. A reserva interna legada continua aplicando o saldo por chave como proteção adicional. A admissão compacta delega à admissão versionada, a autorização limita o custo pela reserva e pelo teto do agente, e o permit e a pausa copiam os limites da revisão. O gravador de perfil 28A agora também carrega os limites vigentes para a nova revisão. A suíte 28B cobre revisão e SHADOW sem materialização paga.

## Preparação para QA

A Web QA está no deployment b0fcfb3c-9265-4df5-82c5-6f15efa3d000, commit 5c5cc7ee961d8454d55735e5e68e3f02f66f1fbd da branch qa/s28c-flight-control-v2-read-only. O projeto Railway de QA é ebeddc5e-bb68-4fce-96b3-a43bb9e4d387 e seu ambiente interno é 5a264f14-4d5b-465d-a327-32607dcb698e. A identidade do Supabase precisa ser shfsjyjxmgwnlexmdkcs. A leitura confirmou revisão 1 DISABLED pausada, admissão false, 171 jobs totais, zero abertos, zero PENDING, 12 UNKNOWN de US$ 18,440742 e um registro de marco zero. O RPC novo ainda está ausente.

1. Antes de qualquer mudança, conferir o SHA candidato, o projeto e serviço QA, a revisão, o histórico imutável, o marco zero, as reservas, jobs, decisões de envio e configuração Railway sem cron. Registrar snapshot e configuração de retorno. Conferir RPCs da 28A, lock singleton e permissões efetivas do novo RPC.
2. Após autorização operacional, aplicar 20261211160000_qa_s28c_flight_policy_edit.sql somente nesse Supabase, em transação. SHA-256 C69088EFA53204866FC0D08D118908D67A361D5845A0DC7717B7BEDA55CF6BC5. Verificar assinatura, EXECUTE somente pelo backend e invariância do snapshot antes de liberar a Web. O DDL exige lock exclusivo breve na tabela de revisões e falha com timeout de cinco segundos. A transação deve validar as revisões históricas contra a nova constraint antes de confirmar.
3. Publicar o SHA candidato na Web QA com o comando abaixo, mantendo QA_FLIGHT_POLICY_WRITES e QA_FLIGHT_RUN_LAUNCHER ausentes ou false. QA_FLIGHT_OPERATIONAL_POLICY_WRITES é independente. Começar com false e conferir healthcheck e o SHA efetivo. Habilitar com true somente dentro da operação autorizada. Versões antigas usam a flag legada e permanecem sem acesso por HTTP quando ela está fechada. As RPCs 28A ainda são acessíveis ao backend privilegiado para os fluxos homologados.

```sh
node scripts/agents/s28c-flight-policy-startup.mjs SHA_CANDIDATO && exec pnpm --filter @compra-car/web start
```

4. Conferir com Admin/Master a mutação auditada, persistência após reload, rejeição de revisão concorrente e de perfil sem acesso. Exercitar DISABLED → SHADOW → DISABLED, restaurar os limites iniciais e pausa por nova revisão auditada, reiniciar e validar com o mesmo startup. Comparar os registros de marco zero, reservas, jobs, decisões de envio e logs. Validar Revisões, Orquestração e Catálogo.
5. Se houver falha, fechar QA_FLIGHT_OPERATIONAL_POLICY_WRITES e manter ambas as flags legadas fechadas. Restaurar a Web somente leitura com o startup que aceita revisão efetiva. O comando antigo com revisão 1 só serve antes da primeira mudança. Preservar todas as revisões registradas e o marco zero durante a recuperação. A presença do RPC no banco não exige removê-lo para fechar a edição.

## Validação local

O PostgreSQL descartável confirmou autorização, conflito concorrente, preservação das reservas, bloqueio dos modos pagos e consumo dos quatro parâmetros pela admissão na prova com rollback. O Playwright confirmou gravação, releitura, rejeição de valor acima do teto, rejeição de revisão antiga, entrada em SHADOW, pausa independente, histórico e restrição de acesso. As mutações do navegador usaram o RPC real no PostgreSQL local. Auth e demais leituras usaram fixtures locais.
O teste de ativação também confirmou o retorno a DISABLED na revisão 5, aceitação da revisão efetiva pelo startup e leitura dos valores persistidos após reiniciar o processo da Web com o mesmo banco descartável. A verificação autenticada no ambiente publicado permanece pendente de autorização operacional.
