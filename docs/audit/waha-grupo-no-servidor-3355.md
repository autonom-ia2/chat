# Quem falou no grupo, nos textos que o servidor monta (#3355)

Continuação da #3329, que limpou a tela. O conector do WAHA grava, na primeira linha da mensagem recebida em grupo, o nome e
o código ou telefone de quem falou. O texto gravado não muda; só a leitura.

A regra fica em `app/services/waha/quem_falou_no_grupo.rb`. Ela só age em mensagem recebida, em caixa WAHA, na linha exata do
conector, sem expressão regular. O que é código e como o telefone aparece vêm de `Waha::NomeAutomatico` (#3330).

| Onde | O que sai |
|---|---|
| Encaminhar (`ConversaCanal::CopiaEncaminhada`) | só o que a pessoa escreveu; mídia sem legenda sai sem texto |
| Sino e push (`Notification#push_message_body`) | o nome e o texto |
| E-mail de aviso (`ConversationDrop#recent_messages`) | o nome e o texto |
| Transcrição enviada por e-mail (`conversation_transcript.html.erb`) | o nome e o texto |
| Ficha da pessoa (`Relacionamentos::Ficha::Conversas`) | o nome e o texto |
| Janela "Encaminhar mensagem para" (`ConversaCanal::DestinosDoEncaminhamento`) | o nome (a janela mostra só a primeira linha) |

O conector também grava uma nota quando não consegue trazer a mensagem ("⚠️ **…", igual em todos os idiomas dele). Em grupo,
ela tem a mesma primeira linha e passa pela mesma regra. Nota da equipe não muda.

Sem nome, aparece o telefone formatado. Nome só com letras invisíveis conta como sem nome. Só com o código, "Participante do grupo".

Na mensagem que chega atrasada ou vem do histórico, o conector acrescenta uma última linha com a data, entre crases
(`` `🗓️ …` `` ou `` `📥🗓️ …` ``, igual em todos os idiomas dele). No encaminhar de grupo, ela também não sai.

Continuam com a linha inteira, de propósito: API, webhooks, o que as IAs leem e as integrações que a conta liga (espelho e
alerta no Slack, transcrição no LeadSquared).

Marcação com @ dentro do texto sai como chegou, com o número. Mostrar o nome é da #3329 (etapa 10).
