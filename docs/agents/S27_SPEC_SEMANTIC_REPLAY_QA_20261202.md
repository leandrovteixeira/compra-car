# Sprint 27 — Spec Agent: reconciliação semântica documental (QA)

## Resultado observado em 2026-12-02

Fonte original: documento **Catálogo_B10 REEV_MY26.pdf**, upload ao produto QA **1237**, run original `c12c578f-b03d-4960-9f97-69febfd4d22b`, 106 claims e 106 findings.

Classificação antiga: **104 SPEC_NEW**, **2 SPEC_AMBIGUOUS**, **0 aliases confirmados**.

Reclassificação sem nova IA: run `d0aff48d-2de4-4882-baf9-d0d02a28fe0a` (**COMPLETED**), 106 hints imutáveis:
- **78 SPEC_AMBIGUOUS / correspondências canônicas sugeridas**, exigindo decisão humana;
- **28 SPEC_NEW / sem candidato suficiente**, incluindo alguns conceitos ausentes e outros que exigem desambiguação de versão, método de medição ou unidade;
- **0** chamadas de IA, **US$ 0** no replay, **0** gravações canônicas, **0** revisões humanas substituídas.

Exemplos verificáveis: `0–100 km/h → PW_0037`; `bateria 18,8 kWh → PW_0028`; `banco do motorista com ajustes elétricos → IN_0008` (tipo numérico no PDF vs booleano canônico; NÃO aplicar automaticamente); `potência de carregamento AC → PW_0029`. `airbags 7` permanece como conceito novo/sem mapeamento genérico; não equiparar a airbags por posição. `tempo de carregamento AC` permanece sem código aprovado.

**Atenção:** o PDF original inclui **pneus traseiros 235/50 VALIDAR**. A extração gerou um finding para `pneus traseiros` sem o aviso no trecho curto. **Não aprovar este dado sem confirmação documental adicional**; este caso permanece um item de qualidade do extrator, independente do matcher semântico. Também não misturar alcance de 900 km WLTP com alcance elétrico Inmetro.

## Arquitetura preservada

Não criar outro Spec Agent nem outras filas. O classificador `classifySupervisedSpecClaims27` agora reconhece conceitos por regras determinísticas seguras e usa `suggestVocabularyMatches27` somente como *review hint*. Somente alias `CONFIRMED` com tipo e escopo compatíveis autoriza `MATCHED_ALIAS`; nomes similares **nunca** são aprovados automaticamente.

Findings `agent_findings` são propositalmente **append-only**: `service_role` tem SELECT+INSERT, não UPDATE. Respeitar isto! O replay gera anotações derivadas em `agent_finding_semantic_hints`, com chave `(finding_id,algorithm_version)` e vínculos preservados, sem recriar 106 findings na fila.

### SQL de setup aplicado somente em QA

```sql
create table if not exists public.agent_finding_semantic_hints (
 finding_id uuid not null references public.agent_findings(id) on delete cascade,
 algorithm_version text not null,
 replay_job_id uuid not null,
 original_action text not null,
 suggested_action text not null check (suggested_action in ('SPEC_NEW','SPEC_AMBIGUOUS','MATCHED_ALIAS')),
 candidate_codes text[] not null default '{}',
 requires_review boolean not null default true check (requires_review=true),
 generated_at timestamptz not null default now(),
 primary key(finding_id,algorithm_version)
);
alter table public.agent_finding_semantic_hints enable row level security;
revoke all on public.agent_finding_semantic_hints from PUBLIC,anon,authenticated;
grant select,insert on public.agent_finding_semantic_hints to service_role;
```

A migração versionada definitiva deve ser incorporada ao fluxo de migrations do repositório, sem reaplicar SQL por engano; **não foi executada em produção**.

## UI e operação

No drawer de `Agentes → Revisões`, a rota autenticada `/admin/agents/review-detail/[id]` lê apenas o hint mais recente, e mostra candidatos junto às sugestões existentes. Um código sugerido sem tipo compatível pode aparecer como texto, mas os controles de validação canônica continuam protegendo a gravação.

**Teste de aceite adicional:** revisão humana de exemplos numéricos (unidade/método), exemplos booleanos, uma opção `scale`, combinação de atributos e casos realmente novos; confirmar ZERO gravações em `product_specs`. No modelo seguinte, o classificador já aplicará as sugestões de origem sem pagar por um novo replay.
