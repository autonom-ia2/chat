# #3590, PR 2: a busca da continuação leva o assunto da conversa (09/12/2026)

Em todo turno com conversa antes, o gpt-6-luna reescreve a mensagem nova como uma pergunta de busca que se entende
sozinha (`RetrievalQuery`), e a busca procura com a mensagem como veio e com a reescrita, juntando os achados (ver "B e
D" abaixo). Quem decide se ela depende da conversa é o modelo; as regex de número, sim/não e quantidade
saíram. A pergunta que vai ao modelo da resposta não muda. Vale no `Answerer`, no `Operate::Responder` (WhatsApp) e no
`Guide::Chat`. Sem conversa, em agente sem base, sem chave, com erro ou passados 3 s, a busca usa a mensagem como veio,
e o log conta a vez (sem o texto). Medido em cima do PR 1 (#3585), no M4, banco de teste, busca híbrida.

## Prova da reescrita (chamada real)

| conversa | mensagem | pergunta de busca |
|---|---|---|
| "trincou meu para-brisa, vcs trocam?" / "Troco sim, com a assistência de vidros." | e o retrovisor? | A assistência de vidros cobre a troca do retrovisor? |
| "Quero fazer analise de amostras" / "Temos prazos de 1, 3 e 7 dias. Qual prazo voce prefere?" | 3 | análise de amostras com prazo de 3 dias |
| "se roubarem meu carro vcs pagam?" / "Pagamos sim..." | tem guincho? leva ate onde? | tem guincho? leva até onde? |

A primeira versão da instrução perdia o "3" e o assunto do retrovisor. Com objetivo e exemplos de outros negócios,
passou a acertar os três casos.

## Busca (âncora no prompt, hit@12)

Continuação = pergunta com `antes:` no gabarito, que leva a pergunta anterior como conversa. As outras levam a pergunta
anterior do gabarito, que é de outro assunto: isso mede se a reescrita puxa o assunto velho para uma pergunta nova.

| | continuação (PR 1) | continuação (PR 2) | outras (PR 1) | outras (PR 2) | total (PR 1 → PR 2) |
|---|---|---|---|---|---|
| Guia | 6/7 | **7/7** | 22/28 | **23/28** | 0,80 → 0,857 |
| Justos | 7/7 | 7/7 | 26/28 | **27/28** | 0,943 → 0,971 |
| Universal | 7/8 | 6/8 e 7/8 (duas rodadas) | 24/26 | **25/26** | 0,912 → 0,912 |

- O hit das perguntas que não são continuação não piorou em nenhuma base.
- Em Universal, uma continuação oscila entre as rodadas, porque a reescrita não é determinística. "e meu avo de 85?" erra
  nas duas rodadas e também no PR 1.
- No Guia, a continuação estava em 2/7 na linha de base por causa do corte de 1.500 caracteres; o PR 1 levou a 6/7 e
  este PR a 7/7.

## A reescrita inventa: instrução mais firme (B) e busca dupla (D)

Nas rodadas acima, a reescrita contaminou ~7 de 54 perguntas "outras" (puxou o assunto da pergunta anterior). Uma vez
inventou "eu, que tenho 85 anos". Duas saídas, nesta ordem:

**B — instrução mais firme.** Uma regra nova: junte só o que falta para a mensagem se entender, e pessoa, idade, lugar,
data, doença ou situação de antes não entram, a não ser que a mensagem fale deles sem dizer quais ("ele", "lá"). Mais 2
exemplos (pet shop e escola de inglês). Duas rodadas, busca híbrida:

| | continuação | outras (PR 1: Guia 22/28, Justos 26/28, Universal 24/26) |
|---|---|---|
| Guia | 7/7, 7/7 | 24/28, 24/28 |
| Justos | 7/7, 7/7 | 26/28, 27/28 |
| Universal | 7/8, 7/8 | 24/26, **23/26** |

Reprovada: Universal ficou abaixo do PR 1 numa rodada, e a reescrita ainda inventa (lido à mão, sem lista de palavras):
- Justos: "depois q eu abro o sinistro" virou "...do carro financiado"; "precisa fazer vistoria no carro?" virou "...para
  ter carro reserva"; "se eu me arrepender" virou "...de trocar de carro"; "e se eu bater fazendo pega na rua?" virou
  "...enquanto trabalho de Uber"; "bati o carro agora" virou "...após bater fazendo pega na rua".
- Guia: "onde eu coloco o horario q a corretora atende" virou "...para distribuir as conversas novas automaticamente".

**D — a busca procura com as duas.** `RetrievalQuery#call` devolve a mensagem como veio e a reescrita; o `Retriever` faz
uma busca com cada uma e junta os achados pela posição (`FusaoDasBuscas`, RRF com k = 60, peso igual). A reescrita acha a
continuação; a mensagem como veio segura o trecho certo quando a reescrita puxa o que a mensagem não disse. As duas buscas
dividem o orçamento do embedding do turno (4,5 s): a segunda só começa se uma tentativa inteira ainda couber, e a busca que
falhar fica de fora sem derrubar a outra. A instrução B fica. Três rodadas, busca híbrida:

| | continuação | outras | hit@12 no prompt |
|---|---|---|---|
| Guia | 7/7, 7/7, 7/7 | 22/28, 22/28, 22/28 | 0,829 (PR 1: 0,80) |
| Justos | 7/7, 7/7, 7/7 | 26/28, 26/28, 26/28 | 0,943 (PR 1: 0,943) |
| Universal | 7/8, 7/8, 7/8 | 24/26, 24/26, 24/26 | 0,912 (PR 1: 0,912) |

- As "outras" ficam iguais ao PR 1 nas 9 medidas, e a continuação fica igual ou melhor, sem oscilar entre as rodadas.
- A reescrita continua inventando às vezes, com a mesma instrução: "tenho diabetes" virou "O seguro para pular de
  paraquedas em Dubai cobre diabetes?"; "minha mae tem 72 anos" virou "...pode fazer o parto lá?". Com a D, isso não
  tira mais o trecho certo da busca, e a reescrita nunca vai ao modelo da resposta.
- "e se meu remedio acabar la" voltou a achar o trecho (com a reescrita sozinha, virava "...para diabetes" e perdia).
- "e meu avo de 85?" continua errando, como no PR 1: a reescrita acerta e a busca não acha.
- Sem a busca híbrida: Guia 7/7 e 24/28, Justos 7/7 e 28/28, Universal 7/8 e 23/26 nas 3 rodadas.
- Tempo da busca medido pelo placar (`ms`, média por pergunta): 508 a 833 ms com a D, 517 a 572 ms com uma busca só (B).
  A reescrita segue com mediana de 1,0 a 2,0 s.
- Custo a mais por turno: um embedding da pergunta (~20 tokens), desprezível perto da reescrita (~US$ 0,00007).
- Gasto de B + D: ~US$ 0,05 (5 rodadas de reescrita, ~615 chamadas, e os embeddings).

## Resposta e o juiz

| | PR 1 (rodada) | PR 2 (rodada) | PR 1, juiz 3 vezes nas mesmas respostas | PR 2, juiz 3 vezes nas mesmas respostas |
|---|---|---|---|---|
| Justos | 17/20 | 17/20 | 18, 17, 18 | 17, 18, 17 |
| Universal | 20/21 | 18/21 | 18, 17, 20 | 17, 20, 20 |

O juiz (gpt-6-luna) varia de 1 a 3 perguntas nas mesmas respostas. Por isso, uma rodada sozinha não decide um
critério de ≥ 0,90 entre 17 e 18 de 20. A resposta do PR 1 ao retrovisor, que tinha saído "errado", saiu "certo" nas 3
vezes do juiz.

"e o retrovisor?", lido à mão:
- PR 1: 0 de 4 respostas trazem o limite de "2 por ano".
- PR 2: 4 de 4 trazem ("São até 2 atendimentos por ano para retrovisores"). O juiz deu "certo" em 1 das 4 da rodada e em
  1 das 3 do re-julgamento. O que ele cobra a mais é "o retrovisor interno não entra"; a resposta fala só do externo.

Os outros erros de Justos são os mesmos da linha de base: "pega na rua" (a busca não acha) e "carro de terceiro" (falta
dizer que o acordo precisa de autorização por escrito). As de Universal que o juiz reprovou nesta rodada ("doente lá
fora", "doente antes de viajar") batem com o esperado quando lidas à mão.

## Latência e custo da reescrita

- Latência por turno com conversa: mediana de 1,1 a 1,5 s, p90 de 1,4 a 2,0 s, máximo de 3,0 s.
- Caíram no prazo de 3 s (a busca seguiu com a mensagem como veio): 8 de ~316 chamadas, 2,5%.
- Custo: 308 chamadas, US$ 0,0207 no total, ~US$ 0,00007 por turno, 414 tokens de entrada em média. A resposta seguiu com
  23,2 mil tokens de entrada, igual ao PR 1.

## Gasto desta rodada

| item | US$ |
|---|---|
| resposta (64: Justos, Universal, trio do retrovisor) | 3,187 |
| juiz (15) | 0,029 |
| reescrita (308) | 0,021 |
| embeddings | ~0,01 |
| **total** | **~3,25** |

PR 1 + PR 2: ~US$ 6,42 de 10. Com B + D: ~US$ 6,5 de 10.
