# Reação mudava o horário da conversa na lista (#3360)

## Causa
No WhatsApp por QR Code, reação, edição, desfecho de ligação e voto retirado chegam duas vezes: como atualização da mensagem
em que mexem e como um aviso novo, escondido (`c2y_hidden`). O servidor não deixa o aviso mexer na última atividade
(`Waha::RichNative::HiddenActivity`), mas a tela trocava o horário do card pela hora dele em `ADD_MESSAGE`. A posição na lista
usa `last_activity_at`, que vem do servidor, e por isso a conversa não subia.

## Decisão
- A tela segue a regra do servidor (`ehRegistroEscondido`): aviso do sistema com `c2y_hidden` entra na memória, porque outras
  telas o usam, mas não troca horário nem contador, nem vira a prévia.
- O voto na enquete e a resposta a convite também têm `c2y_hidden`, mas são mensagem recebida. O servidor sobe a conversa e
  conta como não lida, então continuam trocando o horário.
- `conversation.updated` e os outros avisos da conversa trazem `timestamp` = `last_activity_at`, que já está certo. O aviso
  `message.created` só leva `last_activity_at` à ordem da lista. Nada a mudar neles.

## Validação
`store/modules/specs/conversations/registroEscondido3360.spec.js`: antes do conserto, os 6 do que precisa continuar passavam e
os 4 do defeito falhavam. Depois, os 10 passam.

Voltar atrás: reverter o PR. Não há migration, flag nem dado gravado.
