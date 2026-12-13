# 28D - Diagnostico e continuidade real Ford

QA apenas. Web original 0759f64b-278b-43d4-bbad-85b2111ae1e6 preservada.
Worker isolado a partir de 43034738. Nenhuma alteracao em Producao/Legacy.

Job original 8ec600b4-2c12-48a1-9790-7e7a0c9b5f55, Ford, SOURCE_MONITOR,
13/12/2026 15:27:37-15:27:47 BRT. Logs e snapshots: 8 fontes, 3 PDF HTTP200,
5 HTML sintetico599; 3 FIRST_OBSERVATION CONFIRMED nao consumidas.

Causa reproduzida: normalizeHtml construiu RegExp com escape de apostrofo
invalido sob flag Unicode. Qualquer corpo HTML/texto chegava a esse SyntaxError,
mas catch convertia a excecao para 599 e perdia status/etapa. Nao ha prova
retrospectiva do HTTP individual dos cinco recibos. GET local atual: todos200.
Classificacao demonstravel: falha interna de normalizacao, nao timeout provado,
URL invalida ou bloqueio HTTP provado. Recibos originais permanecem intactos.

As tres fontes PDF foram recuperadas e seus hashes conferem exatamente com o
piloto. Maverick: 2 paginas, edicao03/2024; Territory: 2 paginas, Titanium AT,
edicao08/2023 no rodape; Ranger: 1 pagina, matriz XL CD/CS/CH MT/AT, motor2.0
170cv/405Nm, MT6/AT6, dimensoes e equipamento separado por coluna. Nenhuma
comprova automaticamente MY2027. Nome de pasta/data HTTP nao define MY.
Conteudo nao foi enviado a MMV: o monitor salva hashes/metadados e eventos,
nao texto extraido, nem AgentRunBundle MMV. O MMV anterior encerrou em05/11.

Durante o piloto, somente Brand foi ligado, depois FIPE/MY. MMV/Spec/Price OFF.
FIPE/MY reusaram trabalhos concluidos com mesmo fingerprint. Cinco escopos
Ford dependem de mapeamento FIPE; Chassi MT/AT e Raptor possuem findings
PRODUCT_YEAR_UNCERTAIN, sem evidencia explicita de MY. Nada autoriza repetir
MY nem atribuir ano pelo nome. Price e Spec dependem de MY canonico; Spec
exige fonte aplicavel e caminho de extracao. Nao ha dependencia Price->Spec.

Falha adicional corrigida: replay Brand deterministico existente estava sujeito
a Gate/reserva como se fosse pago. Excecao limitada ao ramo que retorna antes
do bloco pago e ao parent COMPLETED do mesmo escopo; provider explicito.
Resultado NULL da admissao agora vira false. Teste PostgreSQL e QA rollback
com service_role comprovam replay permitido, pago/parent invalido negados.

Correcao de observabilidade: recibo por URL preservado no job a cada snapshot,
com etapa, HTTP recebido, codigo normalizado, duracao, bytes/hash, snapshot e
estado da evidencia. HTTP4xx/5xx conta indisponibilidade sem virar599; corpo
falho preserva HTTP recebido. Sem mensagens arbitrarias/credenciais/corpos.
Persistencia de snapshot falha preserva recibo de transporte no job.

Validacao: 58 testes focados passaram, typecheck9 pacotes passou; gates globais
lint/test/format possuem divida em codigo nao alterado (13 testes core falharam,
1576 passaram; format435 arquivos). Build e operacao final: PENDENTE.

Resultados novos, IDs e encerramento: PENDENTE apos deploy Worker QA.
