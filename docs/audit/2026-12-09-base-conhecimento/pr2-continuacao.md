# #3590, PR 2: a busca da continuação leva o assunto da conversa (09/12/2026)

Em todo turno com conversa antes, o gpt-6-luna reescreve a mensagem nova como uma pergunta de busca que se entende
sozinha (`RetrievalQuery`). Quem decide se ela depende da conversa é o modelo; as regex de número, sim/não e quantidade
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

PR 1 + PR 2: ~US$ 6,42 de 10.
