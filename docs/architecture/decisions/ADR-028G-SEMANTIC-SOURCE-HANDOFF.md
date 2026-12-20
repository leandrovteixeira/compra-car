# ADR 28G — handoff semântico na orquestração existente

Data: 20/12/2026. Escopo: QA. Decisão implementada para concluir a Sprint 28G.

Snapshots recebem `semantic_document` limitado: revisão, texto normalizado,
identidades literais e fingerprint. Hashes anteriores não são substituídos.
Eventos recebem estado semântico, motivo, destino, job e histórico de transições.
Não se cria fila, página, aprovação ou controle adicional.

O core distingue baseline, relevante, irrelevante e desconhecido. Ruído é
descartado somente quando demonstrável. Corpo anterior ausente é dependência de
evidência. A extração Kia liga o rótulo da aba ao painel correspondente e separa
PY de MY. O parser genérico aceita Vehicle/Car schema.org com marca/modelo/versão
explícitos e visíveis. Dados de fonte não são instruções nem scripts executáveis.

O claim existente reconcilia eventos sob o lock global atual. Brand verifica
somente snapshots oficiais aprovados e produz recibo determinístico. MMV consome
o recibo, reutiliza correspondências canônicas exatas ou publica propostas pelo
contrato atual de Revisões/Apply. Não há autoaceite nem escrita de Products pelo
MMV. `consumed_by_job_id` só é preenchido após conclusão do Brand com run persistido.

Marca habilitada e autoRun podem iniciar uma única leitura natural se não houve
SOURCE_MONITOR após a ativação atual na UX. A transição OFF→ON é recuperada das
revisões efetivas; monitores históricos não anulam esse bootstrap. Isso não muda
a agenda UX. Fontes inalteradas não criam
jobs Brand/MMV. A unidade de replanejamento continua sendo MMV: MY existente não
dispensa FIPE ausente. Novos anos explícitos alimentam reuso MY existente; anos
já canônicos não justificam repetir MY. Revisões bloqueiam apenas seu escopo.
Spec/Price continuam sujeitos aos caminhos homologados e dependências existentes.
O fingerprint inclui revisões, política e propostas por produto. FIPE usa o
created_by original para os próximos estágios sob controles/admissão existentes,
sem representar voto humano ou autorização paga.

Quatro helpers puros usados pela guarda receberam EXECUTE apenas para
service_role após reprodução READ ONLY da falha 42501. Retomada automática
limita-se ao mesmo job sem efeitos anteriores, ao pai MMV semântico e à janela
de uma hora, com no máximo um slot por ciclo e erro anterior no recibo.

Fingerprint identifica o trabalho. Recibos congelados preservam IDs entre
reinícios. O boot reutiliza run comprometido ou libera o slot para retomada do
mesmo job determinístico quando a política permitir. Nenhum POST é refeito.
Locks/guardas globais permanecem. O novo caminho não faz reservas financeiras.

MMV pago continua separado e limitado pela admissão/Gate/orçamento/recibo atuais.
Brand/FIPE não ganham autorização paga. Nenhuma UNKNOWN, limite, switch ou revisão
UX é alterada. Supabase fica nos adaptadores. Funções são privadas ou service-role-only.

Limites: texto normalizado permite comparar capturas futuras; não reconstrói HTML
perdido. Relevância não resolve identidade canônica. Novas identidades seguem a
revisão/aplicação atual, e ambiguidades não são aplicadas.

Provas e resultados: `docs/agents/S28G_SEMANTIC_KIA_RESULTS.md`.
