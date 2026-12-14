# Reação mudava o horário da conversa na lista (#3360)

## Causa
No WhatsApp por QR Code, alguns eventos gravam um aviso novo, escondido (`c2y_hidden`, `Waha::RichNative::Inbound.hide!`), e
vários também atualizam a mensagem em que mexem. São eles: reação, edição, exclusão (pelo cliente ou pelo painel), desfecho de
ligação, cabeçalho de álbum, voto ou resposta a convite que não vira mensagem (retirado, repetido, antigo, sem a flag ou numa
conversa resolvida de quem já tem outra mais nova aberta) e, sem a flag, o aviso de visualização única. A mensagem da empresa
apagada direto no celular grava uma nota visível, que troca o horário como antes. O servidor não deixa o aviso mexer na última atividade
(`Waha::RichNative::HiddenActivity`), mas a tela trocava o horário do card pela hora dele em `ADD_MESSAGE`. A posição na lista
usa `last_activity_at`, que vem do servidor, e por isso a conversa não subia.

## Decisão
- A tela segue a regra do servidor (`ehRegistroEscondido`): aviso do sistema com `c2y_hidden` entra na memória, porque outras
  telas o usam, mas não troca horário nem contador, nem vira a prévia quando chega com o painel aberto.
- Fora desses casos, o voto na enquete e a resposta a convite também têm `c2y_hidden`, mas são mensagem
  recebida. O servidor sobe a conversa e conta como não lida, então continuam trocando o horário.
- `conversation.updated` e os outros avisos da conversa trazem `timestamp` = `last_activity_at`, que já está certo. O aviso
  `message.created` só leva `last_activity_at` à ordem da lista. Nada a mudar neles.

## Limites
- **Contato que só ligou, sem nenhuma mensagem:** ao recarregar, a API manda só a última mensagem, que é a escondida, e o card
  mostra o texto dela, como antes. Com o painel aberto, a prévia agora fica na linha da ligação.
- **Três avisos fora de ordem:** se a escondida e a atualização de uma mensagem nova chegam antes da criação dela, o horário e o
  contador só se acertam no próximo aviso da conversa. Antes o contador acertava e o horário ficava errado.
- **Conversa aberta:** a escondida continua avisando a tela para rolar, como antes. Fica na #3362.

## Validação
`store/modules/specs/conversations/registroEscondido3360.spec.js`: antes do conserto, os 6 do que precisa continuar passavam e
os 4 do defeito falhavam. Depois, os 10 passam.

Voltar atrás: reverter o PR. Não há migration, flag nem dado gravado.
