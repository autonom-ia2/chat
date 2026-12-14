# Rolagem da conversa: reação e mídia que carrega (#3362, #3366)

## Reação leva ao fim quem lê o histórico (#3362)
A reação, a edição e o desfecho de ligação chegam também como um registro escondido. `ADD_MESSAGE` avisava a tela para rolar,
como se fosse mensagem nova, e isso também marcava a conversa como lida. Agora o registro escondido entra na memória sem avisar.
A reação continua aparecendo na hora, porque vem na atualização da própria mensagem.

## Foto cortada embaixo (#3366)
A conversa rolava até a mensagem quando ela entrava na lista. A foto e o vídeo só ganham altura depois de carregar, e ninguém
rolava de novo. No envio, a foto entra no lugar da mensagem provisória, o que também não rola. Já era assim no Chatwoot.

`components-next/conversa-canal/midiaNoFim.js` guarda se a pessoa está no fim da conversa:
- **No fim:** a tela a levou até lá, ou ela rolou até 40 px dele. Continua no fim quando uma mídia carrega e quando a lista muda
  sem mensagem nova: edição que aumenta a última, álbum do WAHA que começa a chegar (o cabeçalho dele é escondido, mas com a pele
  aparece como "Recebendo fotos").
- **Na faixa de não lidas:** quando a foto não lida carrega, a faixa volta ao alto da tela, até a pessoa rolar ou a faixa sair. Se
  a conversa cabia inteira, ela também continua no fim quando a lista muda sem mensagem nova.
- **Subiu, abriu "Ler mais" ou foi à citação ou à mensagem do link:** fica onde está.

A foto menor que o lugar reservado faz o navegador recuar a rolagem sozinho. Isso não conta como a pessoa ter subido.

A faixa de não lidas, ao sumir com a conversa no fim, deixava 55 px cortados: a altura dela era descontada duas vezes. Corrigido.

No e-mail novo, com o mais recente no topo, nada muda.

## Legenda com uma letra por linha (#3366)
Enquanto a foto não carregava, o balão não tinha largura. `LugarDaFoto.vue` reserva o lugar dela pela proporção (`width` e `height`
do anexo). Sem as medidas, reserva uma foto deitada, e o balão muda de tamanho uma vez, quando ela carrega.

## Limites
- Sem a pele do WhatsApp, a mensagem nova continua levando ao fim quem lê o histórico. É a regra do Chatwoot. O voto na enquete
  entra nessa regra, porque é mensagem recebida.
- Texto que abre sozinho bem depois do clique conta como conversa no fim até a pessoa rolar.
- Se a foto não lida demorar mais que a faixa (5 segundos), a conversa fica onde estava.

## Validação
- `registroEscondido3360.spec.js`, `midiaNoFim3366.spec.js` e `lugarDaFoto3366.spec.js`.
- Chrome sem janela, com a tela de verdade e dados inventados, com e sem a pele, em 1440 e 390 px. Quanto faltava para o fim:

| | Sem o conserto | Com o conserto |
|---|---|---|
| Foto enviada | 276 a 627 px | 0 |
| Foto recebida | 292 a 650 px | 0 |
| Conversa sem não lidas, aberta com três fotos no fim | 950 a 1952 px | 0 |
| Botão de descer com a foto carregando | 292 px | 0 |
| Fotos deitadas e em pé juntas, sem as medidas, 72 aberturas | - | 0 em todas |

| | Sem o conserto | Com o conserto |
|---|---|---|
| Reação com a pessoa no histórico, sem a pele | levada ao fim | não sai do lugar |
| Conversa aberta numa foto não lida, parte visível da foto | 52 de 358 px | 358 de 358 px |
| Balão com foto em pé e legenda, carregando | 18 x 1456 px | 254 x 393 px, o tamanho final |

Não foi conferido em Safari, Firefox e celular de verdade.

## Voltar atrás
Reverter o PR. Não há migration, flag nem dado gravado.
