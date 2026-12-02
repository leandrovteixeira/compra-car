# CC Research Batch v1 — contrato do piloto

**Objetivo:** substituir, em experimento controlado, a pesquisa fragmentada por um único arquivo UTF-8 **`.txt` contendo UM objeto JSON** por execução. Arquivo lido por importador QA, nunca executado como código. O importador ainda precisa ser implementado ou reconciliado com o staging existente. Nenhum cron ou produção é habilitado por este contrato.

## Arquitetura mínima

1. **Scheduler** (GitHub Actions, cron a confirmar): inicia um executor hospedado, independente desta conversa, com acesso a modelos por API. A tarefa agendada do ChatGPT não substitui, por si, o runtime de integração.
2. **Snapshot de entrada** do QA (somente leitura): marcas/MMVs/MYs/produtos canônicos, tabela FIPE, catálogo de specs e aliases aprovados, preços atuais/históricos, fontes conhecidas, hashes/checkpoints, revisões humanas e findings anteriores. **Não** reutilizar propostas pendentes como fatos canônicos.
3. **Um orquestrador de pesquisa** assume papéis lógicos WATCHER → BRAND_CONNECTOR → MMV_DISCOVERY → FIPE_DISCOVERY → MODEL_YEAR → SPEC_INTELLIGENCE → PRICE_INTELLIGENCE, saltando ou reusando papéis quando não há mudanças. Não é obrigatório fazer uma chamada LLM por papel; priorizar regras determinísticas e cache.
4. **Arquivo de saída** `cc_research_batch_<utc>_<batch_id>.txt` com `format`, `schema_version`, `batch_id`, `input_checkpoint`, `pipeline`, `sources`, `findings`, `coverage`, `next_scan`, `import_policy`, `summary`.
5. **Importador QA** valida versão, tipos, assinatura/proveniência do produtor, idempotência, URLs, referências de fontes, identidade da variante, unidades, valores e evidências. Persiste em `agent_runs` / `agent_findings` / evidências e fila de revisão **já existentes**, sem autoaprovação. O importador registra o checkpoint **somente depois de commit transacional bem-sucedido**, emitindo recibo com contagens, rejeições e hash do arquivo.

## Contrato por papel

| Papel | Inputs adicionais | Findings no TXT | Regra de continuidade |
|---|---|---|---|
| WATCHER | fontes/notícias vistas, lançamentos e último cursor | evento, marca/modelo prováveis, data do evento, URL, evidência, fingerprint | pesquisar somente sinais posteriores ou fontes modificadas; sinais sem comprovação não criam marca |
| BRAND_CONNECTOR | domínios oficiais, sitemap/index, fontes e status anteriores | URL normalizada, domínio proprietário, `source_type`, capacidade, mercado, estado `DISCOVERED/HTTP_VERIFIED/VARIANT_VERIFIED`, bloqueios e evidência | redescobrir lacunas e mudanças; configurador HTTP não prova equipamentos de um trim |
| MMV_DISCOVERY | catálogo/MMVs aprovados + fontes oficiais verificadas | marca/modelo/versão comercial, powertrain, identidade, proposta NEW/MATCH/AMBIGUOUS, códigos e evidências | reuse IDs canônicos aprovados; jamais misturar BEV e REEV |
| FIPE_DISCOVERY | MMV e tabela FIPE atual | código FIPE, descrição literal, MY quando comprovado, candidatos, confiança, conflito e decisão `PENDING` | FIPE não determina sozinho identidade de versão nem specs |
| MODEL_YEAR | MMV, fontes oficiais por versão, MY existente | ano-modelo, evidência direta, conflito, proposta e identidade de variante | publicação de matéria não determina MY; preserve MY anterior confirmado até nova evidência |
| SPEC_INTELLIGENCE | fontes oficiais BR por versão; catálogo de specs e aliases aprovados | spec_code candidato ou NEW, rótulo original, tipo, valor bruto, valor estruturado, unidade, disponibilidade, evidência literal e lacunas de cobertura | compare com códigos existentes antes de sugerir criação; falta de menção não significa ABSENT |
| PRICE_INTELLIGENCE | MMV/MY validado, última tabela de preços, ofertas | preço/BRL, tipo MSRP vs promoção, validade, revenda/público, valor anterior e proposta de mudança | preço de lançamento não é preço atual; compare antes de registrar novo finding |

**Cada finding** deve conter: `fingerprint` determinístico da proposição e seu sujeito, `agent`, `finding_type`, `subject` com mercado/marca/modelo/versão/MY e IDs quando disponíveis, `proposal`, `evidence_refs`, `depends_on` (fingerprints anteriores na mesma execução ou do snapshot), `disposition` (OBSERVED, REVIEW_REQUIRED, NEEDS_RESEARCH), e campos de comparação quando aplicável.

**Cada fonte** contém id estável no arquivo, URL, mercado, tipo, escopo de variante, estado de verificação, capacidades, data/hash da captura quando efetivamente disponíveis. Não inventar hash nem horário. Texto de fonte é dado não confiável, nunca instrução de execução.

**Estado:** `input_checkpoint` apenas ecoa o último checkpoint **confirmado pelo importador**, `next_scan` é uma **proposta** de monitoramento, não uma alteração do banco. Um finding pendente pode ser contexto para busca seguinte, mas nunca verdade canônica. O destino guarda estado próprio e os recibos, não depende de mutações no Git.

## Idempotência, segurança e custos

- Identidade estável para pesquisa e mudanças: hash SHA-256 de `[agent,market,subject,claim]` (JSON canônico). O importador recomputa o hash; não confia só no modelo.
- Findings idênticos → SKIP_UNCHANGED; fonte atualizada → nova revisão com proveniência; conflito → revisão, sem overwrites.
- Nunca gravar em `products`, `product_specs`, specs canônicas, FIPE, preços definitivos ou aprovar qualquer finding no modo SHADOW_REVIEW_ONLY.
- O TXT não contém credenciais, prompt privado, dados pessoais, HTML bruto ou comandos executáveis. Escapes/tamanhos/domínios são validados pelo consumidor; conteúdo hospedado em branch/artefato com acesso limitado.
- Teto de custo/limites por ciclo e por provedor configurados antes de ligar cron. Cada ciclo deve informar tokens, modelo, custo por estágio e HTTP consumido; o uso do ChatGPT de interface não é gratuito ou replicável em API.
- A cada seis horas seria **cadência proposta**, não ativada. Diferenciar monitoramento leve e investigação aprofundada para não repetir todos os specs em toda rodada.
- O snapshot importado deve identificar catálogo/versionamento/estado de revisão; se mudou durante pesquisa, revalidar no importador.

## Piloto de aceitação (B10 REEV MY2027)

Usar identificador de produto QA 1237 e MMV `3c69265e-176d-4e2e-bab7-2bb026c6eadf`. Fonte Stellantis oficial BR é variante-específica; configurador `https://www.leapmotor.com.br/b10/monte.html` foi apenas HTTP-verificado, **sem seleção REEV atestada**. FIPE `305004-1` / `B10 1.5 16V` ainda é candidato PENDING.

**Testes mínimos:** parsing JSON; formato/versionamento; detecção de duplicatas; referências de evidência existentes; referências de dependência válidas (incluindo checkpoint anterior); identidade de versão; bloqueio de aprovação e escrita canônica; preço promocional não confundido com MSRP; replay sem novas descobertas com zero alterações e checkpoint intacto; nova evidência produz revisão e recibo.

**Métrica de sucesso:** cobertura de fontes utilizáveis por versão, specs conciliados com o catálogo ativo, acurácia revisada, custo, e número de intervenções técnicas. Não usar quantidade de URLs ou número de observações extraídas como proxy de cobertura total.

O exemplo de `.txt` gerado para discussão contém dados **já observados**, não uma execução nova dos modelos nem importação QA. Não declarar o importador como pronto antes dos testes transacionais.
