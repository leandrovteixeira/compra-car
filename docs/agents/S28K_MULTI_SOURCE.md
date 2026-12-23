# 28K · Enriquecimento BAIC em QA

Em 23/12/2026, o worker a22d12d5 (Railway 192fad12-1040-42ab-b8e3-53c1d99e93f3) confirmou duas leituras da [página do T1](https://www.baicauto.com.br/veiculos/arcfox-t1). Snapshot 5675bb5c-e3a9-4b1b-8abd-365c9ecde671. As duas versões tinham MY 2027 pela FIPE, sem ano de produção informado. A página não declara o MY.

## Origem dos bloqueios

O extrator interrompia main no fechamento do primeiro article e perdia a matriz comparativa. O monitor agora associa cada célula ao cabeçalho e ao rótulo da versão, além de conferir o preço do cartão com o painel correspondente. A confirmação considera duas leituras separadas por pelo menos cinco minutos, inclusive quando o documento semântico completo é idêntico e o restante da página é dinâmico.

O Planner exigia os dois anos na página. Sem painel elegível, Spec procurava uma validade técnica anterior e Price caía na exigência de permissão para o caminho compacto. A nova regra conserva os anos do produto e admite a coluna sem ano quando há uma única identidade ativa, sem outro MY concorrente, com fonte oficial recente confirmada. O job usa o provedor determinístico official-panel com limite de zero chamadas e zero dólares. A seleção filtra unidades, textos, divergências e equipamentos opcionais. As condições comerciais ficam na evidência e o MSRP proposto exige revisão. Nenhum preço foi publicado.

| Produto | Job Spec | Job Price | Finding NEW_PRICE | Valor proposto |
| --- | --- | --- | --- | --- |
| 1296 PRO | d1aef2a0-720c-4b89-a536-585c09290d39 | 599827cb-240b-4a39-8462-f73eaa0d5c67 | 0b69c40e-58dd-4a01-a0ac-d37c52fc999a | R$ 129.900 |
| 1297 MAX | df6511ea-6fb4-45b7-826f-609f820681ec | 6d87f07a-6955-498a-86d7-ad877a809777 | 63d73c81-03d8-423f-ac50-d3649c432df2 | R$ 139.900 |

33 Specs distintas por produto, ainda com cobertura parcial. No PRO, cinco registros comprovam ausência. Os dois preços têm início desconhecido e término em 31/12/2026. O PRO também depende da disponibilidade das primeiras 600 unidades. Na UX de Revisões, conferir versão, vigência e condição comercial antes de decidir.

## Ano-modelo e continuidade

A FIPE exata permanece prioritária. A ausência de candidato reabre a busca FIPE na janela seguinte do Flight Control. Uma consulta negativa repetida não invalida o recibo de MY. A evidência oficial pode vir de páginas e documentos cadastrados no conector ativo e com domínio permitido. O monitor usa unpdf 3.1.0 para PDFs textuais de até 8 MB, 100 páginas e 300 mil caracteres. Não executa OCR. O vínculo literal de modelo e versão com ano-modelo alimenta a reutilização existente. Uma linha ambígua pode produzir uma opção de interpretação no Budget Control com OPENAI_MODEL_YEAR_API_KEY. Mantêm-se revisão, limites e controles existentes.

O [T5 MAX](https://www.baicauto.com.br/veiculos/arcfox-t5) teve nova busca FIPE 6b3af035-c755-49b5-b220-0e1d24d1a835 com duas requisições e zero candidatos. A captura f7f31586-eb8f-41ea-82fc-4e7b09d2f0db não identificou MY. A verificação local complementar do [manual](https://www.baicauto.com.br/servicos/literatura-tecnica), maior que o limite automático, não encontrou indicação explícita de MY nas 300 páginas. Foi preservado o único job MY f3b51e05-283f-4be1-91e5-379650f8bd5e, sem produto ou inferência paga.

No primeiro ciclo de reconsulta, o papel do worker recebeu 42501 ao validar a função de leitura qa_s28k_fipe_years. Foi concedida execução ao service_role e o Planner recuperou os três jobs afetados antes da chamada externa, mantendo os erros nos recibos. Dois Compass também foram reconsultados. O candidato 017106-9 do Blackhawk ficou pendente. A revisão 694 manteve as quatro marcas ligadas, SUPERVISED e frequência 4 vezes ao dia. Foram preservadas 65 reservas, incluindo 16 UNKNOWN, e 101 eventos de uso. Gasto incremental zero.

## Verificações

- 22 testes de core e 77 do worker aprovados. Cenários de provedor, credencial, Gate, limite, falha e liquidação com simuladores.
- scripts/agents/test/s28k-fipe-my-rollback.sql e supabase/tests/s28k_multi_source.sql aprovados no estado do piloto. FIPE sem MY e FIPE tardia foram testadas com funções temporárias isoladas. A opção ambígua foi testada apenas como entrada sintética. A retomada financeira usou o primeiro bloco de supabase/tests/s28i_flight_finance.sql em rollback.
- Typecheck e build passaram. A segunda alteração do monitor foi verificada com typecheck e testes do worker e build do Railway. A suíte global registrou 1.616 testes aprovados e 13 falhas no core, 8 erros de lint e 1.124 arquivos com formatação divergente.
- Migrações QA 20261223184158, 20261223184602, 20261223184653 e 20261223184913. Sem alteração de produção ou Legacy.
