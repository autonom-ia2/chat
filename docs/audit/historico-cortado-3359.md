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

**Volta da conexão (`conferirNaVolta`).** A tela pede as 20 últimas pela data e, se elas não alcançam o que já tinha, tudo o que
há entre a primeira da memória e elas. A lista fica completa sem depender de saber quando a conexão caiu, e quem lê o histórico
continua onde estava. A marca da última mensagem, gravada na queda (`setConversationLastMessageId`), saiu: ela envelhecia com
duas quedas seguidas, com a sincronização que falha e com a troca de conversa. Outros pontos:
- A edição ou a exclusão perdida na queda também aparece. A que chega durante a conferência não volta atrás.
- Confere as 500 últimas da memória. As anteriores ficam como estão.
- Se o trecho tem 1000 ou mais, contando as já carregadas, ou se a abertura da conversa tinha falhado, a conversa é relida do
  fim e a tela vai até lá.
- Importadas anteriores à primeira da memória não entram: vêm ao rolar.

**Reler do fim (`relerDoFim`).** A conversa volta a ser as 20 últimas, como ao abrir. Vale também quando a mensagem do link não
veio na resposta, ou quando a lista mudou enquanto o histórico da abertura vinha.

**Trecho por buscar (`lacunaApos`).** O link da busca continua trazendo até 1000 mensagens a partir da procurada. Se o
servidor cortou, a tela guarda onde parou e busca as seguintes quando a pessoa chega a uma tela dali. Ao ir para o fim (botão
de descer, mensagem enviada ou mensagem nova de quem estava no fim), a conversa é relida do fim.

**Link da busca.** A mensagem que já está na memória aparece com o histórico antes dela. A que não está é buscada até a última
da memória, mesmo se a conversa já estava carregada.

**Mensagem que falhou ao enviar.** Só existe na tela. A rolagem parte da primeira gravada: partir da que falhou daria resposta
vazia e a conversa como toda carregada. Se a releitura traz a gravada antes da resposta do envio, a provisória sai.

## Limites
- Com um trecho de 1000 mensagens ou mais na volta, quem lia o histórico vai para o fim da conversa. A conta inclui as já
  carregadas, até 500: com 40 na tela, são cerca de 980 novas.
- Cada volta da conexão pede de novo as mensagens já carregadas da conversa aberta, até 500. Antes pedia só as novas.
- Importada gravada sem aviso, com data entre as que já estão na memória ou depois delas, só aparece quando a conversa é
  conferida ou relida. Vale também para a conversa fechada que está na lista. A etapa 5 do #3325 avisa a tela no fim da
  importação.
- Sem a pele do WhatsApp, com um trecho por buscar, qualquer mudança na conversa (etiqueta, por exemplo) leva ao fim, como hoje,
  e a conversa é relida de lá.
- A citação de uma mensagem que está no trecho por buscar não é achada.
- O aplicativo, o site e a API pública continuam com os limites de hoje.

## Validação
- `store/modules/specs/conversations/historicoCortado3359.spec.js`: a store de verdade contra um servidor simulado com as regras
  e os limites de `MessageFinder`. Os testes da volta da conexão de `ordemDaMensagem3346.spec.js` vieram para cá.
- `components-next/conversa-canal/specs/trechoQueFalta3359.spec.js`: a tela pede o trecho e vai para o fim.
- Simulação de 800 sequências aleatórias (queda, falha de rede, importação, link, envio que falhou, mensagem ao vivo no meio das
  buscas): nenhuma com mensagem faltando, repetida ou fora de ordem. Com a conferência desligada de propósito, 212 de 300.

## Voltar atrás
Reverter o PR. Não há migration, flag nem dado gravado.
