# ADR 028 — identidade progressiva e aplicação única (QA)

Status: implementada em QA; homologação operacional completa e visual PENDENTES.

## Auditoria e decisão

O catálogo possui catalog_mmvs, MYs, aliases confirmados e products, mas não possui
registro canônico de MM independente. Há um registro histórico de TANK 300 sem versão
em catalog_mmvs; será preservado, exposto como contexto histórico de MM e excluído das
listas operacionais de MMV. Não se atribuirá uma versão artificial a esse registro.
watcher_candidates guarda observações, não um catálogo canônico. O cadastro grava
produtos diretamente; a revisão recente exige evidências e justificativas redundantes.

Adicionar catalog_models, relacionado aos MMVs existentes, sem mover/apagar registros.
Evoluir a origem dos MMVs para aceitar entrada administrativa auditada sem inventar
finding/run de agente. Usar um dedupe e uma primitiva transacional de aplicação em
adapter-supabase/Postgres, compartilhados por operadores, agentes autorizados e guardas
de materialização. Revisões continuam no ledger existente e usam VINCULAR/CRIAR/REJEITAR.

MM não implica versão, MY, produto, Spec ou preço. MMV não implica MY confirmado.
products mantém sua identidade histórica e associação explícita. Editar produto reavalia
o vínculo e nunca renomeia um MMV compartilhado. Dedupe usa marca/modelo/versão comercial;
MY não participa. Alias confirmado é prova de equivalência; similaridade é apenas alerta.

Novas decisões guardam ator, origem, contexto, fontes e idempotência. Fingerprints ficam
no contrato técnico, fora da interface principal. Fontes ficam em detalhes recolhidos.
Arquivamento e rejeição resolvem a obrigação sem excluir produto nem inventar evidência.
Avaliações legadas de 27/12 e arquivo de 25/12 são preservados.

A evolução é aditiva e QA-only. A ingestão e o Planner usam batches, LIMIT antes de
avaliações pesadas, checkpoints e backoff. Não há chamadas de IA na busca nem execução
manual de trabalho pago. Política 696, Ford OFF, cinco marcas ON, frequência 4x/dia,
Gate e UNKNOWN não são alterados. Production e Legacy intocados.

## Entrega verificável

A: MM/MMV; B: aplicação e dedupe; C: Cadastro/Revisões; D: reconciliação incremental;
E: dependências independentes; F: recibos técnicos e comprovação operacional separada.
Testes revertidos não são homologação operacional. Inspeção autenticada permanece
PENDENTE se indisponível; não bloqueia desenvolvimento ou deploy QA.

O serviço compartilha aliases confirmados de MM e MMV. Proveniência administrativa
usa eventos próprios, sem findings artificiais. A API antiga de aplicação tornou-se
SECURITY DEFINER com search_path vazio e EXECUTE somente service_role, mantendo
ator ativo, aprovação/fingerprint e verificações de prova/job. Primitivas internas
não são expostas ao cliente. O Worker é atualizado a partir do seu SHA realmente
publicado, preservando especialistas mais recentes que a base do Web.

Documentos semânticos 28G.1 já armazenados permitem reavaliar lacunas sem mudanças
de fonte ou novas chamadas de IA. Rótulo literal e domínio aprovado são necessários;
MY não é inferido. Detalhes, limites, riscos, regressões e plano visual estão em
docs/agents/CANONICAL_IDENTITY_PIPELINE_RESULTS.md.
## Decisão de produto — reconciliação em uma confirmação

A UX não distingue produto de identidade canônica. A busca unificada retorna
seleções estáveis com token; o backend verifica o registro e resolve sua identidade
na transação existente. CRIAR reutiliza equivalências em vez de solicitar nova ação.
Não se adiciona catálogo paralelo. Somente equivalentes exatos e únicos por MY são
associados automaticamente; colisões permanecem pendentes e dados são preservados.
Origem pública QA fixa corrige o POST atrás do Railway sem confiar em headers de
proxy fornecidos pelo chamador. Inspeção autenticada e vínculo real de 1173 ficam
para a sessão do operador conforme sua escolha explícita.
