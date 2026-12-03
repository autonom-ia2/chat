# Marcar uma pessoa do grupo com @ (#3329, etapa 10 do #3325)

Como funciona e por quê. Telas aprovadas em 03/12/2026.

## O que a pessoa vê

1. Em conversa de grupo, digita `@`. A lista abre com as pessoas do grupo.
2. Busca por nome, com ou sem acento, ou por telefone. Quem começa com o que foi digitado vem primeiro.
3. Escolhe. O nome entra azul na mensagem. Azul quer dizer "esta pessoa vai ser avisada".
4. Envia. O balão mostra o mesmo nome, em azul.

Regras da lista:

- Sem nome conhecido, aparece o telefone, no fim da lista.
- Sem nome e sem telefone, a pessoa fica fora. O código do WhatsApp nunca aparece.
- O número da própria caixa fica fora.
- Nome repetido no grupo entra na mensagem com o fim do telefone: `@Ana Souza (final 1582)`.
- Se ainda assim dois rótulos ficariam iguais (mesmo nome, sem telefone ou com o mesmo final), o segundo leva um número: `@Ana (2)`. Sem isso, só uma das pessoas seria avisada.
- A busca só olha o telefone quando o que foi digitado parece um telefone, com 4 números ou mais. `10` e `10h` procuram no nome.
- O que foi digitado na busca nunca se perde. Fechou sem escolher, volta para a mensagem.
- Ninguém encontrado e a pessoa digitou espaço: a lista sai da frente.
- Não carregou em 8 segundos, ou deu erro: a lista sai da frente e uma linha avisa que a mensagem vai sem marcar ninguém.
- Enter com a lista ainda carregando fecha a lista e devolve o texto. O Enter seguinte envia.
- A lista abre com o cursor logo depois do `@`. Um `@palavra` que já estava no texto não abre ao voltar à conversa. Um `@` sozinho no fim do rascunho abre.
- Se o `@` ficou no campo sem marcar ninguém, digitar `@` de novo reabre a lista, em vez de virar `@@`.
- Com a lista aberta, o primeiro toque fora dela só a fecha, inclusive no botão de enviar.
- Apagar dentro ou no fim de um nome azul tira a marcação inteira.

## Quando a lista abre

Todas ao mesmo tempo: resposta pública, `whatsapp_api_group` na conversa, caixa `Channel::Api` com `waha_provider` e a flag `whatsapp_rich_native` na conta.
Sem a flag, o `waha_text` não sai e a marcação iria como texto comum.
`whatsapp_api_group` também é verdadeiro na caixa híbrida, que envia por outro caminho. Por isso a caixa é conferida à parte.

## Arquivos

| Onde | O quê |
|---|---|
| `app/services/waha/client/grupos.rb` (novo) | `GET groups/:id/participants/v2` e a agenda da sessão |
| `app/services/waha/pessoas_do_grupo.rb` (novo) | junta participantes e nomes; guarda por 5 minutos |
| `app/services/waha/marcacao_no_grupo.rb` (novo) | troca o nome escolhido pelo código da pessoa, só no `waha_text` |
| `app/controllers/api/v1/accounts/conversations/pessoas_do_grupo_controller.rb` (novo) | a leitura da lista |
| `app/services/waha/rich_native/retry_keeps_mentions.rb` (novo) | o reenvio mantém a marcação |
| `components-next/conversa-canal/marcar-no-grupo/` (novo) | lista, aviso de falha, cor no campo e no balão |
| `config/routes.rb`, `waha/rich_native/outgoing_hints.rb`, `edits.rb` e `silent_update.rb` | toque mínimo |
| `WootWriter/Editor.vue`, `ReplyBox.vue`, `Text/FormattedContent.vue` | toque mínimo |
| `conversaCanal.json` em `en` e `pt_BR` | textos |
| `package.json` | declarar `prosemirror-state` e `prosemirror-view`, que o editor já usa, na mesma versão |

Conector do WAHA: nada. Migration: nenhuma. Flag nova: nenhuma.

## Leitura da lista

`GET /api/v1/accounts/:account_id/conversations/:conversation_id/pessoas_do_grupo`

```json
{ "payload": [{ "id": "100000000000001@lid", "name": "Ana Souza", "phone_number": "+5511900000001" }], "complete": true }
```

- Acesso: herda de `Conversations::BaseController`. Só lê quem já vê a conversa.
- Conversa que não é de grupo em caixa WAHA: 404. Motor fora do ar ou lento: 503.
- Motor certo: `ConversaCanal::ClienteDoMotor.para(canal)`, porque há mais de um.
- A lista do WAHA não traz nome. Ordem: contato do painel com nome escrito por alguém, agenda do celular da caixa, nome do perfil. `Waha::NomeAutomatico` diz o que não é nome.
- A agenda é pedida uma vez por sessão, e não uma vez por pessoa. Se só ela falhar, a lista sai com os nomes do painel e os telefones, com `complete: false`. Essa lista não fica guardada no servidor, e a tela pergunta de novo depois de 1 minuto.
- Prazos: 4 s para o grupo e 3 s para a agenda, sem repetir o pedido, abaixo dos 8 s da tela.

## Formato enviado

A mensagem guarda o nome, então o balão, a busca e os avisos ficam legíveis:

```json
{
  "content": "@Ana Souza (final 1582) pode conferir?",
  "content_attributes": {
    "whatsapp_mentions": [{ "id": "100000000000002@lid", "text": "@Ana Souza (final 1582)" }]
  }
}
```

`OutgoingHints` troca `text` por `@100000000000002@lid` antes da formatação, e o conector já lê isso em grupo, no texto e na legenda.

- Na resposta a uma lista que chegou (#3327), a troca vem antes do `OptionReply`: a linha da opção sai igual ao título, e o resto da mensagem leva a marcação.
- O `id` vai como o WAHA devolveu: `@lid`, ou só os dígitos quando é `@c.us`.
- Só entram marcações que continuam inteiras no texto.
- O conector só reconhece no começo ou depois de espaço, e com o código separado do que vem depois. A troca segue a mesma regra, a de nome mais longo primeiro, sem expressão regular.
- Só vale em resposta pública de grupo em caixa WAHA. Código fora de dígitos com `@lid` ou `@c.us` é ignorado.
- Sinais de formatação, link e variável (`*`, `_`, `~`, crase, `[`, `<`, `{` e outros) saem do nome dentro da mensagem. O painel os leria como formatação. Na lista, o nome aparece como é.
- Negrito em volta do nome tira a marcação no conector. O campo tira a formatação do trecho azul.
- O balão troca a pontuação do texto (`D'Ávila` vira `D’Ávila`). O azul procura o nome das duas formas.
- O nome vem de fora e o título da lista é HTML: precisa ser escapado.
- As marcações do rascunho ficam guardadas por conversa, como a citação. Sem isso, voltar à conversa mandaria o nome como texto comum.

## Editar e reenviar

- **Editar:** o conector troca só o texto, sem marcação. A mensagem editada mostra o nome como texto comum no WhatsApp, e quem já foi avisado não é avisado de novo. O painel tira o azul junto, para não prometer o que não há.
- **Tentar de novo depois de falha:** a mensagem mantém `whatsapp_mentions`, junto da citação que o reenvio da caixa WAHA já mantém (#3373), e o pedido de reenvio ao conector leva o `waha_text` com o código.
- **Encaminhar:** a cópia leva o texto e não leva a marcação.
- **Áudio:** não tem texto, então não tem marcação.

## Só se prova num grupo de teste real

1. A pessoa marcada recebe o aviso, em grupo que usa `@lid` e em grupo que usa número.
2. O telefone (`pn`) vem preenchido na lista, e quantas pessoas têm nome.
3. O tempo até a lista abrir num grupo grande.
4. Vários arquivos na mesma mensagem: o conector põe a marcação em cada parte. Conferir se a pessoa recebe um aviso ou vários.
5. O que acontece com a marcação quando a mensagem é editada.
6. A lista com o teclado aberto, em iPhone e Android reais. Se cortar, o conserto é no `CaretAnchoredPicker`, que é compartilhado.
7. Apagar um nome azul com o teclado do Android, que nem sempre manda a tecla como o computador.
8. O formato de uma marcação recebida. Só depois disso o nome entra nela.
