# Compatibilidade da revisão de preço comercial — QA

29/12/2026. Branch `fix/qa-commercial-price-review`. Correção operacional aplicada
somente ao Supabase QA `shfsjyjxmgwnlexmdkcs` e ao Worker do projeto Railway QA
`ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. O nome interno do ambiente Railway é
`production`; o projeto Production separado não foi acessado.

## Resultado real

Finding preservado: `86cf5d3e-1619-4ed2-8118-95e1b833133f`, produto 1173,
GWM Ora 5 BEV58 MY2027. A RPC já consumida pela Web retorna:

```json
{
  "verified": true,
  "valid_now": true,
  "observed_amount": "169990.00",
  "startsOn": "2026-12-01",
  "endsOn": "2026-12-31"
}
```

O período contém 3.469 caracteres de condições exclusivas da BEV58, incluindo
reserva, Pix, estoque e demais restrições, sem BEV45. A página de condições é
aceita pelo domínio oficial, conteúdo e proveniência, sem exigir MODEL_PAGE.
O início/fim são os declarados nessa seção, não os de campanhas vizinhas.

Fingerprint original `e4f2ed2a32ecc30fbd4f1bb4972961ea995058e7777fdf6378cb5246f8af8c8a`,
created_at e updated_at de 14:55:42.786458Z continuam iguais. Às 17:57:47Z:
zero decisões e zero publicações para o finding. Nenhum finding substituto criado.
A proposta e a evidência bruta anteriores continuam disponíveis como histórico;
a projeção da Web usa `period.commercialTerms`, que contém o trecho corrigido.

Worker ativo: commit `a440de473be6b83687f097a8bde9e8e4be1bbf7b`, deployment
`ced72fe3-4447-4c71-94ed-72b40b5d20d0`, SUCCESS. O primeiro deploy da correção
`2def1a59-1031-4cec-bc6d-f79ba68ebc07` registrou às 17:53:34Z:
`COMMERCIAL_REVIEW_PROOFS {verified:1, blocked:1, providerCalls:0, costUsd:0}`.
Uma prova é a seção de condições; a outra captura é a página de modelo sem MY
explícito e permanece insuficiente. Não houve chamada paga para esta correção.

## Auditoria do caminho completo

1. A Web publicada (`6534f7b6ca014acabf41b7a2761e023cb503bdfd`) usa
   PriceFindingReviewSupabaseAdapter para consultar identidade, preços publicados,
   revisões e `qa_s28h_price_review_evidence`.
2. resolvePriceReview confere produto/MMV/MY, moeda/valor, prova verificada e
   vigência. A mesma prova permite rejeição de evidência válida expirada e bloqueia
   sua aprovação. Terminais/publicações anteriores bloqueiam nova decisão.
3. `s28_decide_price_finding` autentica administrador, bloqueia a linha, valida
   fingerprint e revisão esperada, identidade canônica, valor e prova atual no
   banco. ACCEPT exige vigência, lock por produto e predecessor esperado.
4. `publish_product_public_price` mantém lock_version, estado publicável, moeda,
   período, predecessor e auditoria. As funções de decisão/publicação não foram
   alteradas por esta correção. Nenhum privilégio novo permite decisão de cliente.

A causa era o roteamento de commercial-source para o verificador específico do
official-panel, que exige observação, estrutura vehicles e metadados do painel.
Além disso, o excerpt anterior incluía o final da BEV45 antes da BEV58. Liberar
somente o provider ou remover checagens teria deixado a comprovação inconsistente.

## Contrato comum e integridade

`qa_price_review_contract` fornece PRICE_REVIEW_CONTRACT_V1 com provider real,
finding, fonte, instante, valor observado, período, condições, verified e validNow.
A RPC antiga mantém sua assinatura para a Web e para a decisão transacional.
Sua consulta preserva o lote legado e materializa cada contrato comercial uma
única vez. O primeiro adaptador por finding levou 8.646 ms para 24 registros;
a correção em lote levou 434 ms no mesmo ensaio transacional, com 24 resultados.
official-panel conserva o verificador anterior, salvo sob
`qa_price_previous_review_evidence`. Os demais provedores históricos mantêm seus
nomes e regras anteriores, sem serem rotulados como official-panel.

Para commercial-source, o Worker existente deriva uma prova por seção a partir
do artefato original. O core escolhe contêineres HTML e limites de identidade ou
campanha; não usa marca/URL/preço conhecido no algoritmo. Preços contraditórios
em cards distintos e campanhas sobrepostas bloqueiam a prova. Datas, MY e termos
precisam pertencer à seção da versão. FIPE, sinal e parcelas não são MSRP.

O adapter de servidor verifica SHA do gzip, descompressão limitada, tamanho e SHA
dos bytes originais, SHA do texto do snapshot e hash do segmento. A derivação é
Node porque a base não oferece descompressão gzip equivalente neste contrato.
Postgres liga a prova ao hash de todos os inputs: finding/proposta, evidência,
snapshot e artefato. Mudança de input invalida a prova anterior automaticamente.
Provas antigas e negativas não são apagadas.

O banco revalida domínio verificado, snapshot HTTP 200, identidade ativa e MY
canônico, valor/moeda/kind, ausência de conflitos, versão da prova, segmento,
datas da proposta e cadeia job/run/recibos. O recibo de captura precisa coincidir
com URL, método, hash e resposta 200 do run concluído. Origem inconsistente,
recibo ausente ou outra oferta aplicável contraditória bloqueiam a revisão.

`qa_commercial_price_proofs` tem RLS, sem acesso anon/authenticated. RPCs auxiliares
são somente service_role. O Worker gera provas no startup e após finalizar sua
coleta, com até 50 inputs por passagem e cache por hash. Sem novo job, worker,
rota de despacho, decisão automática ou atualização de catálogo. Provas de PDF
ou formatos sem segmento verificável ficam bloqueadas; não se inventa suporte.

## Regressões e verificação

Rodada focada final: 36 testes aprovados (22 core, 4 adapter, 3 Web, 7 Worker).

- Core: separação BEV45/BEV58 e suas vigências, MY não emprestado, FIPE/sinal,
  contradição no mesmo trecho e entre cards, preservação de promoção expirada.
- Adapter: gzip, SHA original, tamanho e texto do snapshot adulterados rejeitados.
- Web: três testes executam a projeção exata do commit Web publicado, obtida do
  Git local, contra o contrato normalizado. Aprovação/rejeição elegíveis,
  expiração e inconsistências verificadas. A Web não precisou de novo deploy.
- SQL real em BEGIN/ROLLBACK: GWM, BAIC em página de modelo, Kia por versão,
  Jeep BLOCKED_SOURCE sem finding fabricado, snapshot inválido, artefato alterado,
  recibo removido, proposta adulterada, FIPE, MY ausente, contradição, expiração
  e recusa de republicação de uma linha já publicada. Nenhuma decisão gravada.
- Painéis BAIC `0b69c40e-58dd-4a01-a0ac-d37c52fc999a` /
  `63d73c81-03d8-423f-ac50-d3649c432df2` e Kia
  `faac591b-bc55-4367-a435-fd5315cbe705` continuam verificados.
- Typecheck completo: 9/9. Build final: aprovado (1m29,881s). CI do Worker incluiu
  os novos testes de prova e a cadeia anterior de guards financeiros/canônicos.
- Lint dos arquivos novos aprovado. Comandos globais executados com falhas já
  existentes: lint 7 erros, pnpm test 13 falhas/1.662 aprovados no core e
  format:check 404 arquivos fora de formato. Testes novos passaram nessa rodada.
  O erro inicial findLastIndex foi corrigido para o alvo ECMAScript do monorepo.
  Node local 24.18, Node do deploy 22.
- Supabase: nenhum issue crítico na checagem posterior. Rollback testado em
  transação, com comparação exata da definição restaurada, seguido de ROLLBACK.

Checksums antes 17:46:32Z e depois 17:57:47Z iguais para produtos, MMVs, MY,
FIPE, Specs, preços publicados, arquivo e política. UNKNOWN permaneceu 16.
Flight 696, SUPERVISED, cinco marcas ON/Ford OFF, frequências e budgets intactos.

## Migrações e rollback

- `20261229174637_qa_commercial_price_review_contract.sql`
- `20261229175623_qa_price_review_provider_provenance.sql`
- `20261229180123_qa_price_review_batched_compatibility.sql`

Rollback: executar `scripts/staging/commercial-price-review-rollback.sql` somente
em QA. Ele restaura a RPC anterior sem remover provas ou histórico. Se necessário,
restaurar o buildCommand do [config anterior](commercial-price-review-rollback-config.json)
antes de redeploy do Worker `f2230139fafe3f6ec693aa7072052aa579ae0f6b`; esse SHA não
possui os novos testes de prova. O contrato novo pode permanecer armazenado para
auditoria. Não reverter migrações anteriores do Flight ou apagar dados.

## Limites

Validação operacional ocorreu no Worker e no banco QA reais; a compatibilidade
Web foi testada contra sua projeção publicada. Não houve clique em aprovar ou
rejeitar na sessão, pois isso registraria uma decisão humana não solicitada.
O conteúdo oficial não foi recapturado para trocar fatos ou gerar outro finding;
foi usado o artefato original íntegro. No legado official-panel, a integridade
continua baseada em snapshot/observações/metadados já disponíveis; não se afirma
que exista artefato bruto recuperável para capturas antigas que não o possuíam.
Production e Legacy não receberam alterações.
