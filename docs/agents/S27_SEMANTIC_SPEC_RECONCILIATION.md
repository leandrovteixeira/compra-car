# Reconciliação semântica do configurador na Sprint 27

O CLI lê uma captura `configurator-full-capture-v1` já existente e um snapshot de catálogo
preparado com SELECT em QA. O fluxo é offline, gera apenas propostas e mantém a cobertura do
worker em `PARTIAL`. Ele conserva a identidade comercial, o código MVS, o MY, o texto original,
a URL, o horário e o valor tipado. A disponibilidade de compra, pacotes e opcionais continua
fora da cobertura desta captura.

```sh
pnpm --filter @compra-car/agents exec tsx configurator/configurator-semantic-cli.ts capture.json catalog-snapshot.json review.json
```

O snapshot contém `catalog` e `aliases`. Cada spec possui `code`, `kind`,
`label`, `category` e, quando aplicável, `unit` ou `scaleOption`. O alias inclui
`label`, `code`, `locale`, `scope`, `kind` e `status`. Considere somente specs ativas
e aliases confirmados e vigentes no momento da consulta. O programa exige um arquivo novo de
saída. O lote e o snapshot do catálogo permanecem fora do Git.

## Regras e revisão

1. Código explícito entre colchetes, rótulo exato normalizado ou alias global confirmado
   podem produzir correspondência determinística quando o tipo e o valor concordam.
2. Uma regra automotiva propõe o código apenas se o significado do rótulo canônico, o tipo,
   a unidade ou a opção de escala ainda coincidirem com o catálogo. Os valores numéricos
   são preservados. Uma família de escala ambígua exige opção explícita.
3. Descrições compostas são desdobradas em componentes. Exemplo: rodas de liga leve com
   medidas de pneus fornecem presença e diâmetro de roda. Largura e perfil são preservados
   para revisão quando falta comprovação do campo canônico correspondente.
4. Valores conflitantes dentro da mesma versão são excluídos da cobertura daquele campo.
   Pacotes e itens condicionais entram em revisão. Lacunas novas são propostas somente
   para casos explicitamente analisados em que a função não apareceu no snapshot, com
   confirmação humana antes de qualquer criação.
5. A fila agrupa propostas de mesmo tipo, código e valor entre versões e preserva as
   evidências separadas. O payload prepara Vincular, Aprender, Ambos e Rejeitar.
   A submissão operacional permanece condicionada à resolução independente do produto
   canônico e ao fluxo de revisão existente. O relatório é dry-run e escreve zero specs.

A etapa de IA tem estado `PENDING`, zero chamadas e orçamento registrado de USD 2 para o
piloto. O manifesto contém somente casos ainda indeterminados e conflitos. A conexão a
um provedor, a reserva efetiva de orçamento e a última validação das respostas ficam
pendentes de credenciais. A etapa determinística não precisa de credenciais.

## Resultado Jeep Compass MY2027

A consulta QA encontrou 320 specs ativas, seis aliases confirmados vigentes e nenhum
produto Compass MY2027. O alias global disponível para largura do veículo é irrelevante
para os itens capturados. O lote tem 284 equipamentos em cinco versões.

O diagnóstico anterior tinha dez correspondências exatas e 274 linhas sem correspondência,
ou 87 rótulos distintos após normalização. O novo relatório mantém as dez exatas e propõe
equivalências de alta confiança para 160 linhas. A cobertura estimada por linha com ao menos
um componente compatível é 170/284 (59,86%). Em 145/284 linhas, todos os componentes modelados têm proposta compatível. A fila
tem 104 decisões agrupadas de 338 ocorrências de componentes, incluindo 49 casos pendentes
de interpretação elegíveis à etapa de IA. A unidade do diagnóstico anterior era uma linha
por equipamento. O novo relatório pode gerar várias decisões para a mesma descrição
composta, portanto a redução de ocorrências repetidas não implica menos decisões atômicas
do que os 87 rótulos únicos do diagnóstico anterior.

Três lacunas aparecem em oito linhas: reconhecimento de placas, Start&Stop e pneus
autovedantes. As descrições de seis e oito alto-falantes coexistem no Blackhawk e na
Série S e foram encaminhadas como conflito. Os vínculos com os cinco MMVs seguem pendentes.
