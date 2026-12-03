# Rolagem da conversa: reação e mídia que carrega (#3362, #3366)

## Reação leva ao fim quem lê o histórico (#3362)
A reação, a edição e o desfecho de ligação chegam também como um registro escondido. `ADD_MESSAGE` avisava a tela para rolar,
como se fosse mensagem nova, e isso também marcava a conversa como lida. Agora o registro escondido entra na memória sem avisar
a tela. A reação continua aparecendo na hora, porque vem na atualização da própria mensagem.

## Foto cortada embaixo (#3366)
A conversa rolava até a mensagem quando ela entrava na lista. A foto, o vídeo e a figurinha só ganham altura depois de carregar,
e ninguém rolava de novo. No envio, a foto entra no lugar da mensagem provisória, o que também não rola. Já era assim no Chatwoot.

`components-next/conversa-canal/midiaNoFim.js` ouve a mídia que carrega no painel e desce se a conversa está no fim:
- "No fim" é quem foi levado até lá pela tela ou rolou até 40 px dele. Quem sobe, mesmo pouco, deixa de ser puxado.
- Quem foi levado à faixa de não lidas, a uma citação ou à mensagem do link fica onde está até rolar.
- Só a mídia desce a conversa. Abrir "ler mais" na última mensagem não rola, para a pessoa não perder o começo do texto.
- No e-mail novo, com o mais recente no topo, nada muda.

## Validação
- `store/modules/specs/conversations/registroEscondido3360.spec.js` e
  `components-next/conversa-canal/specs/midiaNoFim3366.spec.js`.
- Chrome sem janela, com a tela de verdade, dados inventados e fotos que demoram 250 ms. Quanto faltava para o fim da conversa:

| | Sem o conserto | Com o conserto |
|---|---|---|
| Foto enviada | 276 a 627 px | 0 |
| Foto recebida | 292 a 650 px | 0 |
| Conversa aberta com três fotos no fim | 950 a 1952 px | 0 |
| Reação com a pessoa no histórico, sem a pele | levada ao fim | não sai do lugar |

Com e sem a pele, em 1440 e 390 px.

## Voltar atrás
Reverter o PR. Não há migration, flag nem dado gravado.
