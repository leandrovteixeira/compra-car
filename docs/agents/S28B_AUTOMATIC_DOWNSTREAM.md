# Sprint 28B — execução downstream automática

Implementação QA: Price source-first usa o mesmo lote determinístico já empregado
por FIPE/MY, Agent Jobs, claim, switches, pausas e telemetria. Não cria fila,
orquestrador, controle administrativo ou camada financeira.

Para Compass Blackhawk 1240 e Série S 1241, ambos MY2027 aprovados pelo operador,
a pesquisa oficial resolveu identidade, MY e preço sem IA. O corpo congelado é
um pedido operacional PRICE_SOURCE_FIRST, não um pedido Responses. Contém alvo,
preço observado, URL e hash de conteúdo. Seu envelope exige maximumUsd=0 e
maximumProviderCalls=0. Contador oficial de tokens é não aplicável: não haverá
envio ao modelo. Não se cria uma chamada paga para confirmar extração já resolvida.

O Worker restringe o catálogo ao produto congelado e confere preço/identidade e
hash de fonte antes de persistir qualquer finding. Divergência interrompe a
gravação. O bundle é preservado no job; parsing, persistência e replanejamento
permanecem auditáveis. Gate e Budget continuam OFF, pois não existe custo de
provedor; os limites globais não são alterados e UNKNOWN Price é preservado.

O autorizador determinístico existente passa a aceitar entradas Price de custo
zero, revalidadas contra catálogo, revisão, fonte congelada e perfil. Um job por
vez; conclusão provoca reavaliação das dependências e o lote encerra em pausa.
Jobs com reserva UNKNOWN para o mesmo produto são recusados. SX concluído e EX
incerto não pertencem ao lote Compass.

Hashes preparados:

- 1240: d1bbde6f409e640337b90848f33352fea54b423cdfbca360fa8ab0db68b547f9
- 1241: b72551b7ba7577ac00e2f211d7d5d879ac9bd27cc8c31bc2c0545576f90e944b

Fonte comercial oficial: https://www.jeep.com.br/compass.html, dados estruturados
versions-data, com identidade de versão e year=2027. Preços observados no preflight:
R$278.990,00 e R$233.990,00. Ainda não representam findings persistidos pelo lote.

Testes focados validam hash, envelope zero, recusa de uso de provedor e divergência
de preço/identidade/conteúdo. Integração PostgreSQL em rollback comprova dois
escopos sequenciais, Gate OFF, nenhuma reserva e fechamento automático.

Operação real e investigação Spec/Ford serão registradas após o postflight.
