# Agentes → Inbox (QA) — documentação do piloto

## Decisão

Preservar Brand, MMV, FIPE, MY, Price e Watcher; acrescentar entrada documental ao **Spec Agent existente**. Salvar PDF deve **automaticamente** enfileirar um `SPEC_INTELLIGENCE` em QA; não criar outro agente, importador ou fila de revisões.

## Implementação

- UI `/admin/agents/inbox`, no submenu Agentes, com seleção obrigatória de produto cadastrado e PDF (máx. 12 MB), lista das últimas execuções e acesso aos runs.
- Autorização admin/master, `APP_ENV=qa`; não mostrar upload ativo em produção.
- Verificação de assinatura PDF, tamanho e identidade canônica do produto. Hash SHA-256 identifica o upload por `productId` e evita repetir o mesmo arquivo.
- Armazenamento privado existente `import-engine-documents`, prefixo `agent-spec-inbox/<productId>/<sha256>.pdf`. Se enfileiramento falhar, apagar upload recém-criado. Armazenamento em backend privilegiado; nenhum token de serviço exposto no browser.
- Persistência na fila existente `agent_jobs` (`job_type=SPEC_INTELLIGENCE`), com referência ao PDF e ao produto; worker QA reivindica automaticamente.
- Worker baixa o PDF, confere hash e identidade do produto, usa o extrator PDF já existente em modo `operatorUploaded` (sem exigir MY igual; requer evidência da versão/modelo), reconcilia com catálogo ativo e aliases CONFIRMED.
- Persistência dos findings e evidências em `agent_runs`, `agent_findings`, `agent_evidence` via `AgentPlatformSupabaseAdapter`. Apenas revisão: `product_specs` e demais dados canônicos NÃO são alterados.
- Budget admission/reconcile atual do Spec Agent, USD2 por orçamento existente, uso da chave `OPENAI_SPEC_AGENT_API_KEY` e flag `QA_SUPERVISED_SPEC_ENABLED=1`.

## Regra de validade

Catálogo de MY anterior pode gerar claims para o mesmo MMV/geração, condicionado à verificação de alterações. Ausência de "MY2027" no PDF não invalida o conteúdo; tampouco aprova automaticamente um campo. Informação marcada `VALIDAR`, incerta ou vinculada a outra versão não é aprovada.

## QA sugerido

1. Acessar `Agentes → Inbox` no ambiente de QA.
2. Escolher produto `Leapmotor / B10 / Ultra-Híbrido / MY2027` (ID 1237).
3. Enviar PDF do catálogo do B10 disponível na pasta do Drive. O arquivo não é lido automaticamente do Drive: deve ser enviado pelo Inbox nesta primeira versão.
4. Confirmar mensagem de upload, job `QUEUED → RUNNING → COMPLETED`, run `OPERATOR_DOCUMENT_INBOX_REVIEW` e claims em Revisões.
5. Conferir números, unidades, páginas e diferenças de MY; reaproveitar carry-over sem sobrescrever specs.
6. Reenviar arquivo idêntico: deve retornar o job existente, sem outro processamento.
7. Testar PDF incompatível, documento corrompido e upload não autorizado: rejeitar.
8. Confirmar zero novas entradas em `product_specs` após execução.

**Estado:** implementação e builds de QA; o upload autenticado real e inspeção dos findings resultantes precisam ser feitos como teste funcional separado. Não declarar piloto documental aprovado até este teste.
