# Aprendizado de extração do Spec Agent

| Mecanismo existente | O que resolve | Limite |
| --- | --- | --- |
| Alias canônico supervisionado | Equivalência entre um nome da fonte e um spec | Não ensina a ler valores nem separa uma descrição composta |
| Separação de conceito e valor e sugestões semânticas | Identifica conceitos e destinos candidatos | Uma descrição pode conter vários atributos compatíveis ou evidência insuficiente |
| Validação do documento no Inbox | Registra correção de uma observação com evidência, revisão de origem e referência ao baseline | A conferência de uma ficha não se torna uma regra para a próxima ficha |
| Captura do configurador | Contextualiza versão, MY e disponibilidade | Equipamento de pacote não comprova presença de série |

## Contrato proposto

Registrar a regra como efeito de uma decisão explícita de aprendizado no
fluxo existente. Guardar a identidade da decisão e do operador, a revisão
de origem, a URL, o hash e a localização do trecho. O conteúdo da regra
inclui método de extração, estrutura verificável, rótulo âncora, destino
canônico, tipo, unidade e transformação permitida. O valor corrigido fica
na evidência histórica. O motor lê o valor da fonte corrente em cada replay.
Um composto tem uma transformação por destino.

Antes de reutilizar, o adaptador deve confirmar versão e MY da captura e
reconhecer a estrutura com marcadores verificáveis. Uma ficha digitalizada
exige leitura independente da mesma região, com retenção da proposta
quando essa leitura estiver indisponível ou em conflito. A resolução do
catálogo deve validar o identificador, o tipo, a unidade e a opção de escala
contra o catálogo vigente. Conflitos com fontes ou com registros existentes
continuam em revisão. O piloto recebe esses segmentos como entrada e gera
propostas em memória. A integração local consulta regras por marca e
método no fluxo documental e do configurador. PDF digitalizado continua
dependendo da conferência independente do trecho. O armazenamento é
versionado e o RPC exige decisão explícita do operador. A implantação da
migração, do worker e da interface de QA deve ser coordenada.

## Interface existente

- **Vincular** mantém a decisão sobre o valor para o produto.
- **Aprender** mostra se a decisão ensina um alias ou uma regra de extração.
  Para extração, mostra o trecho corrente, o método, a transformação, o
  destino e o resultado de um replay antes da confirmação.
- **Ambos** usa as mesmas validações de vínculo e aprendizado e registra
  os dois efeitos com proteção contra repetição.
- **Rejeitar** preserva a observação e sua evidência e não ativa regra.

Em descrições compostas, mostrar uma linha por destino na mesma revisão.
Exibir disponibilidade e versão no trecho, incluindo a identificação de
pacotes. A aprovação de uma regra deve ficar distinguível da aprovação do
valor para um produto.

## Medição do piloto

O replay usa segmentos de regressão derivados das fichas do Sport e do
Longitude e da captura oficial do Longitude. Compara duas alturas com
transcrições incorretas, dois equipamentos omitidos e dois atributos
contidos em uma descrição composta. O piloto mede o comportamento com
evidência disponível. A taxa de recuperação de novas capturas e a qualidade
do reconhecimento automático da estrutura precisam de uma validação com
documentos fora da amostra.

## Roteiro curto de QA

1. Em uma validação documental com trecho conferido, abra a altura do Sport
   e do Longitude. Confira o resultado de 1632 mm e 1628 mm em Aprender.
2. Na revisão do configurador do Longitude, confira os destinos individuais
   de uma descrição de rodas e pneus, com 18 pol. e 225 mm.
3. Confira Faróis Full LED e Câmera de ré em evidência explícita de série.
   Um farol condicionado a pacote não deve oferecer proposta de série.
