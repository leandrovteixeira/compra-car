# ADR 28 · Admissão financeira no Flight Control de QA

15/12/2026 · Decisão limitada à integração de revisão do MMV Discovery em BR.

## Política e escopo

O formulário de Orçamento salva quatro valores em USD e a concorrência em uma revisão atômica. O ator vem da sessão admin/master. A RPC verifica perfil ativo e revisão esperada sob o lock do orçamento. A Visão Geral continua com confirmação. A configuração inicial segue intocada. A ausência de teto por job equivale a zero. Salvar o orçamento define jobUsd e o limite do estágio MMV_DISCOVERY. A abertura na Visão Geral grava o Gate e a decisão versionada. O campo antigo pilot_brand recebe um marcador se vazio. A elegibilidade usa as marcas canônicas habilitadas.

Os controles de implantação que isolam QA e o acesso administrativo continuam necessários. Permanecem os máximos de segurança de US$ 10/mês, US$ 1/dia, US$ 0,50/agente por dia e uma vaga global. O teto por job deve ser positivo e caber no menor limite. O Worker é serial. As janelas financeiras são UTC. Pendências e UNKNOWN após o marco financeiro comprometem saldo até reconciliação.

O fluxo histórico dependia de marca de piloto, carteira pré-criada, permissões de Price, lote, perfil com exposição zero e flags de CLI. Permanecem as rotinas e concessões históricas. Nenhuma delas concede envio sob a nova política. Não se abre lote simultâneo de FIPE ou Price pela nova RPC. As outras etapas permanecem sem autorização paga nesta integração. Não há alteração em Produção ou Legacy.

## Execução

A RPC de polling chama claim_next_agent_job primeiro. Quando ociosa, usa o mesmo lock, fila e qa_s28e_windows. Auto run ligado permite execução imediata. Com Auto run desligado é necessária janela aberta. A revisão MMV considera conflito entre comunicado e configurador oficiais, sem decisão registrada ou MMV ativo de mesmo modelo e versão. O hash das evidências independe da revisão. Um envio autorizado consome esse escopo inclusive em caso de incerteza. Não há escrita automática no catálogo.

Antes do POST, o Worker valida a credencial e reserva no ledger. A autorização fixa revisão, claim, hash do corpo UTF-8 e exposição. O Gate confere novamente política, janela, marca, agente, saldo, reserva e envio único. A integração usa Responses sem ferramentas, redirects, armazenamento remoto solicitado ou retries. A estimativa limita a entrada a bytes do corpo mais margem de 1.024, até 8.192, e a saída a 800 tokens. Para gpt-4.1-mini-2025-04-14 usamos US$ 0,40/0,10/1,60 por milhão de tokens de entrada/entrada em cache/saída, arredondando para cima ao microdólar. Rever a tarifa antes de trocar o modelo.

Com uso confirmado, o recibo, tokens, custo calculado, execução e parecer são gravados em uma transação. Sem envio autorizado, o ledger registra PROVEN_NOT_SENT. Sem recibo após autorização, mantém UNKNOWN. O poll encerra claims abandonados após cinco minutos. A liberação de saldo incerto exige evidência. Não repetir uma tentativa após ALLOWED.

## Piloto do Product Owner

Com Gate desligado, manter só Volkswagen e MMV Discovery ligados, 1x/dia, 12h de São Paulo e Auto run desligado. Salvar 10 / 0,10 / 0,10 / 0,05 / 1 no Orçamento. Verificar o candidato T-Cross Urban, finding a95c5528-6454-4314-9ebb-ced81119b053. Só então confirmar SUPERVISED, pausa desligada e Gate ligado na Visão Geral antes da janela. Conferir o ledger e desligar o Gate após a observação. Restaurar a política anterior pela UX. A frequência é recorrente e novas evidências podem abrir outro escopo.

A revisão 634 foi observada com Gate desligado, exposição acumulada de US$ 0,009131 e três UNKNOWN após o marco. Reserva estimada de US$ 0,002021. No PostgreSQL isolado com dados sintéticos e dependências de despacho simuladas, 500 tokens de entrada (100 em cache) e 100 de saída liquidaram US$ 0,000330. Foram verificados os quatro tetos, janela, hash incorreto, Gate fechado após reserva, repetição e incerteza. Não houve autorização para ensaio pago em QA. A validação com sessão real, recibo OpenAI e faturamento continua pendente.
