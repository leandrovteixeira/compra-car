# Verificação de cobertura do Global AI Gate

Contrato `qa_s28_gate_openai_send/v1`. Cada verificação deve registrar
serviço, ambiente, commit, deployment, versão do contrato, estado de
compatibilidade e timestamp UTC, sem segredos. A cobertura só é
comprovada quando a versão implantada usa o transporte comum, o serviço
alcança o RPC com a identidade de serviço e um teste negativo demonstra
zero envios. Registro ausente, versão divergente ou verificação vencida
impedem concluir isolamento global.

| Serviço | Base QA inspecionada | Situação |
| --- | --- | --- |
| Agent worker | deploy 18464d50, commit 9fa5bf31, branch integration/s27-supervised-ford-pipeline | Gate local na integração. Deploy atual sem cobertura |
| Watcher AI | deploy fb0c4184, branch sprint-24-watcher-local, base local e83ba85d | Adaptadores locais preparados a partir da branch específica |
| Web QA | deploy 931e5334, commit f9eb0dd2, branch qa/s27d-spec-value-review-20261106 | Cliente Web local separado. Deploy atual sem cobertura |
| Batch e pilotos | Workflows da branch de integração | Gate local. Runners só podem enviar sob identidade QA reconhecida e autorização |
| CLIs externos | Checkout e ambiente do operador | Não verificados enquanto existirem versões antigas ou ambientes fora do inventário |
| Media Enrichment | Nenhum cliente direto separado localizado | Serviço externo ou setup fora do repo ainda não confirmado |

## Ordem e recuperação

Confirmar projeto QA, revisão DISABLED pausada e fontes externas.
Antes de instalar, obter autorização para impedir novos envios pelas
versões antigas e provar drain. Manter jobs determinísticos onde
segregáveis. Aplicar o RPC em QA com registro de migration. Implantar
worker, Watcher e Web pelos respectivos commits e coordenar alteração
dos workflows. Testar alcance de RPC e OFF sem provedor, depois fluxos
determinísticos. Registrar deployment e timestamp por serviço.

Se o deploy for parcial, preservar o isolamento compensatório das
versões antigas. Revisão pausada protege apenas processos integrados.
Só restaurar uma versão antiga quando a origem paga estiver isolada.
Não restaurar permissões de envio até confirmar cobertura e drain.
