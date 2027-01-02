# M4.2B - Preflight apos certificacao Railway de artefatos

Tentativa de instalacao M4.2B.2: [NO-GO por diferenca de capacidade operacional do Worker](PLANNER_V2_M42B2_QA.md), antes de qualquer migration ou alteracao QA. A distribuicao inerte continua certificada; nao comprova presenca de navegador no runtime.

**Gate de distribuicao Git/Dockerfile: PASS no escopo inerte M4.2B.1. Cutover: NO-GO ate preflight operacional e nova decisao explicita.** [Evidencias e limites](PLANNER_V2_M42B1_ARTIFACT_QA.md). Nenhuma etapa QA da [proposta de corte](PLANNER_V2_M42B_EXECUTION_PROPOSAL.md) foi executada por esta certificacao.

## Assets e procedimento homologados

- Release Git `5047ff71a5d11ce192853965895b2c7f0bb0de95`, branch congelada `release/m42b1-inert-5047ff71`, cinco Dockerfiles explicitos, base Node por digest/pnpm fixo e hashes verificados nos builds Railway.
- Configuracao temporaria inerte separada do CMD da imagem; perfis literais e fonte fixada por commit. Nenhum token de packages ou registry privado necessario.
- Retorno exercitado: selecionar alvo comprovado, **restaurar V1/5 com skipDeploys=true antes de iniciar**, entao redeploy da imagem desse alvo e verificacao de perfil/digest/healthcheck. Redeploy sozinho nao restaura variaveis. Nao substituir por rollback de V1/1.
- Evidencias funcionais/financeiras: M4.2A.4, separadas dos recibos de distribuicao. Este ensaio nao prova execucao dos agentes no Railway.

## Gates pendentes antes de qualquer mudanca QA

1. Aprovar pacote atualizado de instalacao, distinguindo configuracao diagnostica de configuracao operacional. Comparar overrides/wrappers atuais e bootstrap candidato; preservar roles, crons, replicas, secrets e controles. Nao limpar wrappers historicos silenciosamente e nao usar seu SHA/hash antigo por conveniencia.
2. Revalidar SHA/tree, hashes, Dockerfiles/ignore, apps/packages e eventuais diferencas dos assets SQL ja aprovados. Nenhuma migration nova foi criada aqui. Aplicacao de migrations QA requer autorizacao separada e preflight integral.
3. Recalcular baseline QA por leitura: V1/epoch/revision, politica 701, catalogo/decisoes/revisoes, financeiro, 16 UNKNOWN/sete handoffs esperados, grants/ACLs, eventos/fronteira e ausencia de execucao viva. Os numeros historicos nao substituem nova leitura.
4. Preparar candidatos nos servicos QA somente quando autorizado, mantendo V1/1 e guarda fechada; fonte/epoch explicitos. Um build novo deve registrar digest e hashes e passar seus gates; nao reutilizar digests locais como prova de igualdade.
5. Garantir alvo de rollback e configuracao V1/5 disponiveis para os servicos operacionais, com identidade, permissoes, janela de retencao e procedimento executavel verificados. **Os servicos temporarios foram excluidos; seus IDs sao recibos, nao destinos vivos.** Nao depender de rebuild urgente ou aceitar pins antigos no inicio. Hobby tem retencao limitada, a verificar no momento.
6. Revalidar limites de concorrencia, budget/preflight, UNKNOWN, settlement e fencing conforme evidencias existentes, sem chamadas pagas artificiais. Nenhum pin de configuracao equivale a CAS.
7. Somente depois propor/autorizar separadamente DRAINING, guarda, CAS V2 e janela natural/fronteira de budget conforme proposta revisada. Qualquer drift restabelece NO-GO; nao improvisar durante corte.

## Riscos residuais e decisao

Build depende de fontes next/font; houve uma falha transitoria. Custos por projeto via billing nao estao habilitados; consumo e estimativa de lista constam nos recibos. Projeto temporario vazio permanece sem recurso faturavel por indisponibilidade de exclusao via conector/CLI autenticado. Format global permanece vermelho em 363 arquivos, regra mantida. Esses limites nao foram ocultados.

**Pronto para decisao sobre preparacao/instalacao QA, sem troca de autoridade. Nao e GO automatico para cutover.** QA operacional permanece V1/1, politica 701 inalterada; Production e Legacy intactos.
