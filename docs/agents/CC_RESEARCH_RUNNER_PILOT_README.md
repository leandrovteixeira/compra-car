# CC Research Runner — piloto executável (QA)

**Estado:** primeiro corte de código; execução live e integração com o importador ainda dependem de configuração e validação. Nada agendado. Não substitui os agentes atuais em produção.

## Arquivos

- `scripts/agents/research-batch-contract.ts`: validação e montagem do TXT/JSON; os sete papéis são representados no lote, sem obrigação de sete chamadas de IA.
- `scripts/agents/research-batch-runner.ts`: modo `--fixture` (custo zero) e `--live` (uma chamada à Responses API com `web_search`). Nunca escreve no Supabase.
- `scripts/agents/test/fixtures/research-b10-{snapshot,draft}.json`: cenário congelado de B10 REEV, contendo somente contexto já conhecido de QA, inclusive FIPE PENDING e seleção do configurador NÃO verificada.
- `scripts/agents/test/research-batch-runner.test.ts`: evidência, idempotência e proibição de aprovação.
- `.github/workflows/cc-research-runner-pilot.yml`: teste/artefato em push; dispatch manual `fixture` ou `live`. **Sem cron.**

## Contrato de execução

GitHub Actions instala dependências, executa Vitest e typecheck, produz **um arquivo UTF-8 `.txt` com JSON** e usa `actions/upload-artifact` (retenção 14 dias). Não cria commits com os resultados e não expõe API keys no artefato.

O modo live é deliberadamente desabilitado quando não encontra `APP_ENV=qa`, `OPENAI_RESEARCH_API_KEY` e taxas válidas. A key precisa estar configurada como secret do repositório. Valores de referência do preço de API **não** são inventados: configurar `RESEARCH_INPUT_USD_PER_1M`, `RESEARCH_OUTPUT_USD_PER_1M`, `RESEARCH_WEB_SEARCH_USD_PER_CALL` como variáveis do repositório, e opcionalmente `RESEARCH_MODEL` (default `gpt-5.6-luna`). O cálculo prévio de US$ 2 é um limite de admissão conservador, **não uma garantia de teto absoluto do faturamento**. O custo é estimado após a resposta a partir da telemetria retornada, sem guardar prompts ou chaves.

O modelo web_search devolve um **rascunho**; o validador normaliza e garante que toda observação referencie uma URL incluída no próprio lote. Todas as fontes pesquisadas entram como `DISCOVERED` e os findings como `REVIEW_REQUIRED`; a saída **não** afirma que URL, trecho ou variante foram verificados por captura independente. O importador futuro deverá comprovar o conteúdo e rejeitar inconsistências antes de qualquer decisão.

## Continuidade / estado

O runner atualmente recebe um `ResearchSnapshot` explicitamente fornecido em JSON. O fixture B10 **não** substitui leitura atualizada do QA. Para rodar a cada 6h com verdadeira continuidade, o exportador read-only precisa gerar snapshot recente do Supabase, e o importador precisa emitir um recibo de checkpoint transacional. A execução seguinte só deve aceitar o último checkpoint confirmado por importação, não o último arquivo produzido.

Na pesquisa seguinte, `approved_facts` são contexto confirmado; `pending_findings` e `known_sources` são apenas pistas. Os fingerprints estáveis excluem descrição/excerto e permitem deduplicar a mesma proposição entre ciclos. Novas fontes são evidências adicionais, não aprovação automática.

## Gates para sair do piloto

1. GitHub Actions executa fixture e publica TXT em artefato com testes PASS.
2. Live gera resultado a partir da API OpenAI com medição de custo. Validar fontes/versões e qualidade substantiva, não só o formato.
3. Adaptar os mecanismos existentes de staging, `agent_runs`, `agent_findings`, `agent_evidence` e Revisões ao contrato e implementar idempotência transacional e recibo. Sem novas tabelas salvo necessidade demonstrada.
4. Repetir B10 com checkpoint; comparar com resultados da primeira execução e testes GWM/Ford.
5. **Somente depois** discutir habilitação de cron a cada seis horas e modelo/provedor alternativo. Nenhum workflow neste piloto escreve canonicamente.
