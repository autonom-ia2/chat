# Mensagem antiga atualizada aparecia como a última (#3346)

## Causa
O aviso em tempo real `message.updated` usava a mutação de mensagem nova (`ADD_MESSAGE`). Conversa ainda não aberta
guarda só a última mensagem. O tique, a edição ou a reação de uma anterior não era encontrado na memória, entrava no fim
e trocava o horário e o contador de não lidas. O banco e a API sempre estiveram certos.

## Decisão
A atualização passa a ter mutação própria (`UPDATE_MESSAGE`), e `ADD_MESSAGE` não muda:

| A mensagem do aviso | O que acontece |
|---|---|
| Já está na memória | Troca no lugar, como antes |
| É mais nova que todas as gravadas da memória | Entra como nova: o aviso dela chegou antes do de criação |
| Falta no meio das carregadas, ou é anterior à primeira e a conversa está toda carregada | Entra na posição certa, sem mexer em horário, contador e rolagem |
| É anterior à primeira da memória, e ainda há histórico para buscar | Não entra. Abrir a conversa ou rolar para cima busca da API (exceção abaixo) |

- "Mais nova" é pela hora e, no mesmo segundo, pelo número da mensagem. A API ordena pela hora com fração de segundo, mas o
  aviso traz só os segundos.
- A mensagem provisória do painel não entra na comparação: a hora dela é a do computador de quem escreve.
- `last_non_activity_message`, a cópia que a prévia da lista usa quando a última da memória é um aviso do sistema,
  também recebe a atualização. Sem isso, a prévia ficaria com o texto antigo depois de uma edição.

## Fora deste conserto
- Dois avisos de **criação** fora de ordem continuam entrando na ordem em que chegam, como antes.
- Atualização de mensagem antiga que chega durante a busca do histórico: vale o que a API devolver. Se a API leu antes da
  atualização, o texto ou o tique antigo fica até recarregar. Antes ficava o novo, mas fora de ordem.
- Mensagem gravada com data retroativa (campanha registrada depois da resposta, histórico importado), com a conversa ainda
  não aberta ou com histórico por carregar: a API busca as anteriores pelo número e pode pular essa mensagem. Antes, uma
  atualização dela a fazia aparecer no fim, como se fosse a última. Agora não aparece até uma busca alcançá-la. A causa está
  no `MessageFinder`, na #3352.
- Envio pelo painel em que a atualização chega antes da criação e da resposta do envio: o balão pode repetir, como antes.

## Validação
- Testes: `store/modules/specs/conversations/ordemDaMensagem3346.spec.js`. Antes do conserto, os 13 do comportamento que
  precisa continuar passavam e os 6 do defeito falhavam. A revisão trouxe mais um caso, o da conversa toda carregada. Os 20
  passam.
- Voltar atrás: reverter o PR. Não há migration, flag nem dado gravado.
