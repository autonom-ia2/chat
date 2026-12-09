# #3570, PR 1: a base do sistema chega inteira ao modelo (09/12/2026)

Decisão do Rodrigo, opção A. As bases que o próprio sistema semeia (Guia da Plataforma, agente contratado Universal e
Justos) continuam com um trecho por bloco `### `, sem corte na semeadura. No prompt, o trecho delas não é mais cortado em
1.500 caracteres. O material que o cliente envia continua cortado em 1.500.

O corte das cláusulas longas em pedaços de até 1.500 caracteres, com o título na frente, foi testado antes e revertido. Os
pedaços ocupavam as 12 vagas da busca, e o hit dos contratados piorou: Justos de 0,94 para 0,857, Universal de 0,91 para
0,794.

## Busca (M4, banco de teste, busca híbrida)

Âncora no prompt = a âncora está num trecho que chega ao modelo.

| | hit@12 da linha de base | âncora no prompt (linha de base) | âncora no prompt (corte em pedaços) | hit@12 (A) | âncora no prompt (A) |
|---|---|---|---|---|---|
| Guia | 0,80 | 0,66 | 0,80 | 0,80 | **0,80** |
| Justos | 0,94 | 0,91 | 0,857 | 0,943 | **0,943** |
| Universal | 0,91 | 0,88 | 0,794 | 0,912 | **0,912** |
| Cauda (10 sondas) | 6/10 | 0/10 | 6/10 | 6/10 | **6/10** |

- Texto que o modelo nunca vê por causa do corte: 0% (achou_mas_cortou 0 nas três bases).
- Limite conhecido da cauda: 4 das 10 sondas não estão entre os 12 trechos da busca. Isso é busca, não corte.

## Resposta (gpt-6.2-sol, juiz gpt-6-luna)

| | linha de base | corte em pedaços | A |
|---|---|---|---|
| Justos | 0,90 (18/20) | 0,90 | **0,85 (17/20)** |
| Universal | 0,90 | 0,762 | **0,952 (20/21)** |

Os 3 erros de Justos com A:

- "e se eu bater fazendo pega na rua?": a busca não acha a âncora, igual à linha de base.
- "se eu bater no carro de outra pessoa vcs pagam o dela?": a âncora está no prompt (6ª posição), mas a resposta não diz
  que o acordo com o terceiro precisa ser autorizado por escrito. A linha de base também errou essa.
- "e o retrovisor?" (continuação de "trincou meu para-brisa"): a âncora está no prompt (2ª posição, Resumo), mas a resposta
  não menciona o limite de "2 por ano". Errou nas 4 vezes com A (1 + 3 repetições); na linha de base, acertou. Os três
  blocos longos da CG sobre vidros (3,2 a 5,2 mil caracteres) agora entram inteiros na 1ª, 3ª e 4ª posições, e a resposta
  segue a CG. A busca dessa pergunta usa só "e o retrovisor?": o PR 2 (continuação com a pergunta anterior) muda a busca.

Critério "resposta ≥ 0,90": cumprido em Universal, não cumprido em Justos (1 pergunta abaixo).

## Custo de entrada

Tokens de entrada por resposta (`crm_ai_usage_events`, feature `agente_placar_resposta`, cache 0):

| | antes (corte 1.500) | A | diferença |
|---|---|---|---|
| Justos | 20.397 | 23.250 | +14,0% |
| Universal | 21.530 | 22.899 | +6,4% |
| média (linha de base, 55 respostas) | 21.100 | 23.071 | +9,3% |

## Gasto desta rodada

| item | US$ |
|---|---|
| resposta e juiz Justos (27) | 1,388 |
| resposta e juiz Universal (28) | 1,407 |
| repetição das 3 perguntas instáveis de Justos (9) | 0,364 |
| embeddings (semeadura e perguntas) | ~0,01 |
| **total desta rodada (opção A)** | **~3,17** |

A rodada anterior do PR 1 (corte em pedaços, com resposta) gastou ~US$ 2,6 no mesmo banco (1,15 milhão de tokens de
entrada). A linha de base gastou US$ 2,61. Somando tudo, ~US$ 8,4 no teto antigo da frente (US$ 10). O Rodrigo
corrigiu o teto: o PR 1 e o PR 2 juntos têm US$ 10 novos, dos quais esta rodada gastou 3,17.
