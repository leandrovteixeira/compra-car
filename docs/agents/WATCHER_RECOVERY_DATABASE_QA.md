# Recuperação Watcher e entrada incremental — banco QA

Migrations aplicadas: 20261230172146_qa_watcher_recovery_contract e 20261230173454_qa_incremental_identity_entry. Objetos privados, grants somente service_role, search_path vazio e RLS no diário novo. A fachada incremental limita a operação a ENSURE com origem MANUAL_INCREMENTAL e mantém o serviço canônico interno sem EXECUTE para service_role. Nenhuma validação preexistente foi alterada.

Resultado real de recuperação: 42 propostas OBSERVED e 50 evidências MENTION reaproveitadas de análises completas e revisões atuais. Replay: zero propostas/evidências novas. Não cria identidades, produtos, confirmação de chegada ao Brasil ou preços. Versões citadas permanecem propostas na nota de evidência para revisão humana. Política 696, dados financeiros e catálogo preservados.

SQL watcher_recovery_and_incremental.sql passou com rollback: replay histórico, gate OFF sem enqueue, MM isolado, MMV sem MY, idempotência/dedupe, produto privado posterior, sinal de reconciliação e ausência de alterações em preços/política. A fachada foi chamada com SET LOCAL ROLE service_role em QA e retornou recibo de MM válido; rollback integral. A função interna continua privada e authenticated não executa a fachada.

Watcher está OFF na política 696; decisão de ativação foi solicitada ao usuário. Scheduler não deve criar jobs enquanto esse controle estiver OFF. A AI legada continua desligada e não foi considerada financeiramente compatível sem investigação adicional. Não há chamada paga manual.

Rollback guardado em supabase/rollback/qa_watcher_recovery_contract.sql; reimplantar versões anteriores da Web/Scheduler antes. Manter propostas, evidências e diário para rastreabilidade. Production e Legacy intocados.

Migrations complementares 20261230174823 e 20261230175314 conectam futuras conclusões de análise à recuperação idempotente, sem chamar provedor. Falhas de projeção não desfazem uma análise concluída: geram recibo CANDIDATE_RECOVERY_PENDING. A saúde consulta o recibo mais recente pela sequência, inclusive quando vários eventos compartilham o timestamp da transação. O trigger respeita WATCHER OFF.

watcher_admitted_cycle_rollback.sql passou com política de teste temporária e rollback integral: quatro janelas por tick, preenchimento das lacunas, replay sem duplicação, encaminhamento de análise e falha de projeção sem perda de análise. A fixture não é visível ao Worker externo e não realiza HTTP nem AI. Após o teste: versão persistida696, WATCHER=false,97jobs,42propostas. Um primeiro ensaio usou estado de fixture inválido CLAIMED; a fixture foi corrigida para o estado RUNNING do contrato real, sem alterar constraints. Nenhuma falha de teste foi mascarada.
