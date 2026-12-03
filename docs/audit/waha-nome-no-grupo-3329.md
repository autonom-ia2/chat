# Nome de quem falou no grupo, sem o código do WhatsApp (#3329, parte antecipada)

Só exibição. O texto gravado não muda, então vale também para as mensagens antigas.

## O que o conector grava

O conector do WAHA põe uma primeira linha na mensagem recebida de grupo
(`buildChatWootMessage`, em `consumers/waha/base.ts`, e o modelo `whatsapp.group.message`,
igual em todos os idiomas que o conector traz). São quatro formatos:

| Gravado | Na tela |
|---|---|
| `👥 *Nome (<telefone>@c.us)*` | Nome |
| `👥 *Nome (<código>@lid)*` | Nome |
| `👥 *<telefone>@c.us*` | telefone formatado |
| `👥 *<código>@lid*` | "Participante do grupo" |

O conector também grava como `@c.us` os endereços que ele não conhece. Quando o número não é de
telefone, a tela mostra "Participante do grupo".

## Onde está

`components-next/conversa-canal/nomeNoGrupo.js` tem a regra (`semCodigoNoGrupo`) e o que as telas
usam (`useTextoDoGrupo`). Sem expressão regular: métodos de texto, e só na linha exata do conector.
Vale só para mensagem recebida em caixa WAHA. O negrito que a pessoa digita é gravado com dois
asteriscos, por isso a linha dela nunca é confundida com a do conector.

Telas: balão (também tradução, legenda de álbum, versões da mensagem editada e o texto copiado pelo
menu), citação no balão e na caixa de resposta, prévia da lista e dos outros cards, frase do leitor
de tela, busca da lista, página de busca e barra de comandos.

## O que continua com o código

Estes textos são montados no servidor e ficaram fora desta parte:

- avisos (sino, push e e-mail);
- trecho da última mensagem na ficha da pessoa e na janela "Encaminhar mensagem para";
- mensagem de grupo encaminhada para outra conversa.
