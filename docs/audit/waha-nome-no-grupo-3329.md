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
telefone, a tela mostra "Participante do grupo". O celular do Brasil guardado sem o nono dígito
aparece como `+55 31 8888-7777`. Nome só com letras invisíveis conta como sem nome.

Quando não consegue trazer uma mensagem, o conector grava uma nota com o aviso dele (`⚠️ **…` ou
`🖼️⚠️ **…`, igual nos 18 idiomas). Em grupo, a nota tem a mesma primeira linha e segue a mesma regra.

## Onde está

`components-next/conversa-canal/nomeNoGrupo.js` tem a regra (`semCodigoNoGrupo`) e o que as telas
usam (`useTextoDoGrupo`). Sem expressão regular: métodos de texto, e só na linha exata do conector.
Vale só em caixa WAHA, para a mensagem recebida e a nota com o aviso do conector. Nota da equipe não
muda. O negrito que a pessoa digita é gravado com dois asteriscos, por isso não se confunde com a
linha do conector. Só uma linha em itálico com o ícone, o nome e um código do WhatsApp, digitada
inteira pela pessoa, ficaria igual.

Telas: balão (também tradução, legenda de álbum, versões da mensagem editada e o texto copiado pelo
menu), citação no balão e na caixa de resposta, prévia da lista e dos outros cards, frase do leitor
de tela, busca da lista, página de busca e barra de comandos.

## O que continua com o código

Na tela, a lista de mensagens que abre num número dos relatórios (`ReportDrilldownCard.vue`).

Estes textos são montados no servidor e ficaram para a #3355:

- avisos (sino, push e e-mail);
- trecho da última mensagem na ficha da pessoa e na janela "Encaminhar mensagem para";
- mensagem de grupo encaminhada para outra conversa.
