# Prévia de revisão semântica do Spec Agent

O adaptador consome `configurator-semantic-review-v1` e um snapshot selecionado em QA.
Ele usa os campos de `ReviewQueueItem` e o estado `WAITING` para produzir uma prévia,
sem criar IDs de casos persistidos, comandos de execução ou eventos de decisão.

## Contrato auditado

A fila existente usa WAITING, POSTPONED, APPROVED e REJECTED. A autorização administrativa
da aplicação exige `admin`. O contrato exige identidade do operador autenticada pelo
servidor, versão do caso, fingerprint e chave idempotente. O RPC S26 persiste decisões
atomicamente para efeitos suportados. O APPROVE genérico para casos SPEC_NEW e
SPEC_AMBIGUOUS tem efeito CREATE_SPEC no contrato puro, enquanto o RPC consultado
implementa APPROVE para conectores, MMVs e anos-modelo e MERGE para MMV ambíguo. Ele
não implementa os três efeitos semânticos de specs. Nenhuma ação da prévia deve ser
enviada a esse RPC. Uma futura execução exige autorização, revisão do alvo e suporte
transacional explícito para specs.

## Escopo dos efeitos da prévia

| Operação | Efeito proposto |
| --- | --- |
| Vincular | Um único produto/MMV/MY explicitamente selecionado, com spec, tipo, valor, unidade e evidência próprios. |
| Aprender | Um alias GLOBAL explícito, sujeito à aprovação do operador. A seleção de MMV é proibida nesta ação. |
| Ambos | Uma seleção de alias e uma única seleção de MMV verificadas separadamente. |
| Rejeitar | Nenhum efeito canônico. |

O adaptador confere o pertencimento de cada evidência ao agrupamento original e impede
que um produto corresponda a duas identidades de fonte. O valor sugerido é pré-preenchido
e somente fica editável no HTML quando ainda falta definição de valor ou alvo. Conflitos
com valores explícitos conservam as alternativas sem permitir vinculação. As edições no
HTML ficam na página. Os controles de ação estão desabilitados.

Aliases são candidatos de campo binário quando o rótulo inteiro tem uma interpretação
simples e o código atual do catálogo é válido. O aprendizado de escala permanece bloqueado
sem família canônica confirmada. Um componente de expressão composta mantém a mesma
referência de evidência que os demais componentes e não promove a expressão integral a
alias. Colisões de alias por escopo são retidas para revisão.

## Resultado do dry-run Jeep Compass MY2027

A consulta em QA conferiu separadamente os MMVs, registros MY, produtos e aliases
confirmados de Jeep Compass. Nenhum dos cinco códigos comerciais teve alvo canônico
resolvido. Foram revalidados 51 códigos de spec. Os nove de escala não tinham família
vinculada no snapshot. As buscas por cada uma das três lacunas incluíram rótulos e
sinônimos em português e inglês nas 321 linhas ativas e inativas. Não houve equivalente
direto nas buscas para reconhecimento de placas, Start&Stop e pneus autovedantes.
Os três cartões pedem validação de catálogo e deixam CREATE indisponível.

As dez correspondências determinísticas permanecem com o valor e a evidência de cada MMV.
Há 104 cartões, 49 interpretativos, priorizados por conflito, impacto, quantidade de
versões e confiança do alvo tipado. Dois cartões preservam seis ou oito alto-falantes
no Blackhawk e na Série S, com ambas as alternativas bloqueadas. O lote tem 187 propostas
individuais com código canônico verificado, 27 sugestões de alias global e zero
vinculações prontas para aplicação. A cobertura estimada é 170 de 284 linhas.

A referência de interação é uma decisão inicial por cartão, 104 no total, das quais
49 exigem interpretação. Uma vinculação futura exige seleção adicional por MMV e a
resolução canônica das cinco versões. Nenhum operador precisa repetir a interpretação
de uma equivalência idêntica em cada versão.

```sh
pnpm --filter @compra-car/agents exec tsx configurator/configurator-spec-review-cli.ts semantic-report.json qa-snapshot.json review-preview.json review-preview.html
```

O snapshot e as saídas contêm evidências operacionais e ficam fora do Git. Nenhuma
decisão, alias, spec ou produto foi gravado.
