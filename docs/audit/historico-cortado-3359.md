# Histórico cortado na volta da conexão e no link da busca (#3359)

## Causa
O servidor tem limite em cada busca, e a tela tratava a resposta cortada, ou vazia, como completa.

| Caso | Limite | O que sumia |
|---|---|---|
| Volta da conexão | 100 mensagens, das mais antigas para as mais novas | As mais novas, inclusive a resposta do cliente |
| Conversa reaberta durante a queda | 20 últimas, sem saber de onde partir | As que ficavam entre as carregadas e as 20 |
| Link da busca | 1000 a partir da procurada | As últimas antes da que já estava na memória |
| Link para a que chegou ao vivo, com a conversa fechada | Intervalo invertido, resposta vazia | O histórico: a conversa era dada como toda carregada |
| Marca de uma queda usada em outra | — | Tudo, menos a última, até sair e voltar |

## Decisão
Só a tela muda. Nenhuma busca do servidor mudou, não há índice nem migration, e o aplicativo, o site e a API pública continuam
iguais.

**Reler do fim (`relerDoFim`).** Quando não dá para completar a lista com certeza, a conversa volta a ser as 20 últimas pela
data, como ao abrir, e o resto vem ao rolar. Fica o que chegou depois da resposta e o que está sendo enviado. Vale quando:
- a volta da conexão traz 100 mensagens ou mais;
- não há marca desta queda: a conversa foi aberta durante ela, ou a lista foi relida depois;
- a mensagem do link não veio na resposta;
- a lista mudou enquanto uma página do histórico vinha.

Com milhares de importadas durante a queda, são duas buscas e 20 mensagens na tela, com a resposta nova no fim.

**Marca da queda.** Passa a ser o maior número que a tela tinha, e não o da última pela data: a importada tem número alto e
data antiga, e partir da última traria a importação inteira de novo. Só vale se a mensagem ainda está na memória. Se uma
sincronização falha, a queda seguinte parte da marca dela.

**Trecho por buscar (`lacunaApos`).** O link da busca continua trazendo até 1000 mensagens a partir da procurada. Se o
servidor cortou, a tela guarda onde parou e busca as seguintes quando a pessoa chega a uma tela dali. Ao ir para o fim (botão
de descer, mensagem enviada ou mensagem nova de quem estava no fim), a conversa é relida do fim.

**Link da busca.** A mensagem que já está na memória aparece com o histórico antes dela. A que não está é buscada até a última
da memória, mesmo se a conversa já estava carregada.

## Limites
- Com 100 mensagens novas ou mais na volta, quem lia o histórico vai para o fim da conversa.
- Importada gravada sem aviso, com data entre as que já estão na memória, só aparece quando a conversa é relida. Também vale
  para a conversa fechada que está na lista. A etapa 5 do #3325 precisa avisar a tela no fim da importação.
- O aplicativo, o site e a API pública continuam com os limites de hoje.

## Validação
- `store/modules/specs/conversations/historicoCortado3359.spec.js`: a store de verdade contra um servidor simulado com as regras
  e os limites de `MessageFinder`. Dos 40 testes, 27 falhavam antes do conserto.
- `components-next/conversa-canal/specs/trechoQueFalta3359.spec.js`: a tela pede o trecho e vai para o fim.

## Voltar atrás
Reverter o PR. Não há migration, flag nem dado gravado.
