# Comentários do anúncio no Instagram (#2196)

Runbook da aba Instagram dos comentários no detalhe do anúncio (Anúncios da Meta › Resultado). O código está em
`Crm::MetaAds::InstagramComments`, `Crm::MetaAds::InstagramPrivateReply`, `Instagram::CommentsClient` e
`Webhooks::InstagramCommentJob`.

## Flag e acesso padrão até a aprovação da Meta

- A aba aparece com as flags `meta_ads_gestao` e `meta_ads_comentarios_instagram` ligadas na conta.
- A permissão `instagram_business_manage_comments` está em **acesso padrão** até a Meta aprovar o pedido enviado em
  14/11/2026. Enquanto isso, ela só funciona para um Instagram cujo dono tem função no app Autonom.ia (administrador,
  desenvolvedor ou testador).
- **Regra:** só ligar `meta_ads_comentarios_instagram` em conta cujo Instagram pertence a alguém com função no app. Hoje
  isso vale para as contas piloto (lista interna) e para uma caixa de testador da equipe.
- Numa conta fora dessa regra, "Entrar de novo" no cartão leva a um erro da própria Meta. A tela não avisa isso, porque o
  aviso ficaria errado depois da aprovação.
- Depois da aprovação, a regra cai e a flag pode seguir o caminho normal de liberação.
- `REQUIRED_SCOPES` não muda. O escopo de comentários só é pedido na reautorização que sai do cartão dos comentários
  (`REAUTH_PURPOSES['meta_ads_comentarios_instagram']`).

## Quem faz o quê

| Ação | Permissão |
|---|---|
| Ver comentários | `meta_ads_view` (ou administrador) |
| Responder, ocultar, mostrar, apagar | `meta_ads_manage` |
| Responder no privado | `meta_ads_manage` e ser da caixa do Instagram (`InboxPolicy#show?`) |
| "Não foi enviado" | `meta_ads_manage` |
| Entrar de novo | `integration_manage` (fluxo de reautorização da caixa) |

Toda ação vai para a Auditoria da conta (`meta_ads_comment`), sem o texto.

## Estados da resposta no privado

A Meta aceita uma resposta no privado por comentário, até 7 dias depois dele, e só em comentário de primeiro nível. A
linha em `crm_meta_ads_comment_actions` (`action = 'private_reply'`) diz em que pé está:

| Estado | Colunas | O que a tela mostra | Como sai |
|---|---|---|---|
| Reservado | `attempted_at` nulo | Nada muda até a resposta | A chamada sai (`attempted_at`, uma vez só, por UPDATE condicional). Se o processo morrer antes, nada foi enviado: depois de `RESERVED_TTL` (2 min) a reserva não vale mais, e quem a perdeu no meio não chama a Meta |
| Em andamento | `attempted_at` recente, sem `failed_at` nem `confirmed_at` | "Enviado no privado, sem confirmação do Instagram. Confira no Direct.", sem o botão | Resposta da Meta |
| Sem confirmação | `failed_at` preenchido (rede, tempo esgotado, 5xx), ou `attempted_at` mais velho que `IN_FLIGHT` (1 min sem resposta: processo morreu durante a chamada, ou a confirmação não foi gravada), e `confirmed_at` nulo | O mesmo texto, com "Se a mensagem estiver lá, não clique", e o botão "Não foi enviado" | O botão aparece na hora com falha de rede, ou depois de 1 min sem resposta. O envio só é liberado pela ação manual de quem gere, depois de conferir o Direct |
| Confirmado | `confirmed_at` preenchido | "Respondido no privado" e o link da conversa | Não sai |

Recusa explícita da Meta (4xx) apaga a linha, e o botão volta na hora.

"Sem confirmação" acontece quando a chamada saiu mas a resposta se perdeu (rede caiu, tempo esgotado, 5xx). A Meta pode
ter entregado, então um segundo envio seria uma DM duplicada. Por isso o botão fica travado até uma pessoa conferir.

**O que fazer quando aparecer "sem confirmação":**

1. Abrir o Direct do Instagram da caixa e procurar a conversa com quem comentou.
2. Se a mensagem está lá, não fazer nada: ela foi entregue.
3. Se não está, clicar em "Não foi enviado" no comentário. O botão "Responder no privado" volta.

## Webhook

O roteador (`Webhooks::InstagramEventsJob#enqueue_comment`, #2200) chama
`Webhooks::InstagramCommentJob.perform_later(instagram_id, 'comments', value_ids, time)`, só com os ids (`id`,
`parent_id`, `from.id`, `media.id`, `media.ad_id`). O job:

- lê o texto e o autor na Graph;
- publica `meta_ads.comment_received`, um evento em memória que nada grava;
- descarta o mesmo comentário por 10 minutos. A chave do dedupe é gravada antes da leitura na Graph e só fica se o
  evento saiu; em qualquer outro desfecho (sem resultado, eco, erro, desligamento do Sidekiq) ela é solta.

O `value` completo antigo ainda é aceito até o fim da transição (#2291, prazo 15/11/2026).

## Privado com botão e "só para quem segue" (#3306)

Seguir é sempre escolha do dono, por post ou anúncio: convidar (o recomendado), só mandar para quem segue, ou não pedir. O
Instagram não aprova exigir que a pessoa siga para receber; a tela avisa isso quando o dono escolhe.

**O botão** é a mensagem de modelo da Meta (`template`, até 3 botões, 640 letras, 20 no nome do botão). Se ela recusar o
modelo no primeiro privado, o mesmo texto sai sem botão:

- com arquivo ou link, os endereços vão por extenso na mensagem. Se não couber em 1000 bytes, o convite sai primeiro; se
  ainda assim não couber, vale a recusa, e o comentário fica com a equipe;
- no caminho de quem segue, o texto pede que a pessoa responda, e qualquer resposta vale como o toque. Nada lê o que ela diz.

**O caminho** (`crm_meta_ads_comment_paths`, uma linha por pessoa e cuidado; `ComentariosIa::Caminho` e `Toque`):

| O que aconteceu | O que a pessoa recebe |
|---|---|
| Pediu no comentário | a primeira mensagem, com o botão |
| Tocou e segue | o arquivo e a mensagem do dono, com o link |
| Tocou e não segue | o pedido para seguir, com o botão "Já sigo" |
| Tocou de novo sem seguir | "ainda não vi você", com o botão, quantas vezes tocar |
| A Meta respondeu sem dizer se segue | a mensagem do dono |
| A Meta está fora do ar | "não consegui conferir agora", com o botão |
| A entrega não saiu | a conversa abre e vai à equipe, uma vez; um novo toque manda o que faltou |

- O toque chega no webhook `messaging_postbacks`, que o app já assina, com o id do caminho assinado por nós e conferido contra
  a caixa e a pessoa. Ele entra na conversa como atividade: o agente da caixa, o robô e as automações não respondem por cima.
- O mesmo toque não é atendido duas vezes (id da Meta), e dois ao mesmo tempo viram um. Quem já recebeu não recebe de novo.
- Cuidado pausado, sem o privado ou sem a flag: o toque vira mensagem comum, para nada sumir.
- Para saber quem segue, a leitura é `is_user_follow_business` no perfil da pessoa, que a Meta só libera depois de ela falar
  com a caixa (o toque ou a resposta).

**O que só um envio de verdade prova:** a Meta aceitar o modelo com botão no primeiro privado do Instagram, e o arquivo
aparecer dentro da conversa.

**Se uma pessoa disser que tocou e nada veio:** abrir a conversa dela na caixa. O toque está lá como atividade; se a Meta
recusou a entrega, a linha seguinte diz, e a conversa está aberta com a equipe.
