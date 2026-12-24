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
- Numa conta fora dessa regra, entrar de novo não traz a permissão. A tela diz "Falta liberar os comentários" e já traz o
  pedido à nossa equipe (#4093, `FaltaLiberarInstagram.vue`). O servidor separa os dois motivos em `reason`: `permission`
  (a Meta não concedeu: códigos 10 e 200 a 299) e `login` (o login venceu: código 190). Só no segundo a tela manda entrar.
- Depois da aprovação, a regra cai e a flag pode seguir o caminho normal de liberação.
- `REQUIRED_SCOPES` não muda. Os escopos de comentários e de números só são pedidos na reautorização que sai do aviso
  (`REAUTH_PURPOSES`, em `Instagram::IntegrationHelper`). A volta do login é só para uma tela dessa lista: Seus posts, o
  post, a conversa ou o anúncio de onde a pessoa saiu, da mesma conta e da mesma caixa.

## Liberar um Instagram enquanto a Meta não aprova (#4093)

1. O pedido chega por e-mail ou copiado, com o @, a conta e quem pede.
2. A equipe cadastra o @ como testador do app, no painel da Meta.
3. A equipe avisa a pessoa das duas coisas que faltam, nesta ordem: aceitar o convite no Instagram (Apps e sites, Convites
   do testador) e abrir o link que veio no pedido (`/app/accounts/<conta>/seus-posts?perfil=…&liberou=1`). Sem ele, serve
   `/app/accounts/<conta>/seus-posts?liberou=1`. A tela pede para entrar no Instagram, uma vez só.
4. Se a pessoa entrar antes de aceitar o convite, a tela volta para o pedido. É só aceitar e abrir o link de novo.

## Quem faz o quê

| Ação | Permissão |
|---|---|
| Ver comentários | `meta_ads_view` (ou administrador) |
| Responder, ocultar, mostrar, apagar | `meta_ads_manage` |
| Responder no privado | `meta_ads_manage` e ser da caixa do Instagram (`InboxPolicy#show?`) |
| "Não foi enviado" | `meta_ads_manage` |
| Entrar no Instagram pelo aviso | `integration_manage` e `inbox_manage`; os outros copiam o link de Seus posts |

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

**Antes de alguém ligar "Só mando para quem te segue":** conferir no painel do app da Meta, em Instagram, Webhooks, que o campo
`messaging_postbacks` está marcado, em cada app em uso (o do login do Instagram e o do login de empresa). O toque no botão só
chega por ele: sem o campo, a pessoa toca e nada acontece, sem erro em lugar nenhum. A inscrição que o código faz por conta
(`subscribed_apps`) não lista esse campo e não o filtra (#2136): o que vale é o painel do app, como nos comentários.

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

- O toque chega no webhook `messaging_postbacks`, com o id do caminho assinado por nós e conferido contra a caixa e a
  pessoa. Ele entra na conversa como atividade: o agente da caixa, o robô e as automações não respondem por cima.
- O toque abre a janela de 24 h da Meta, como uma mensagem. A hora do último fica na conversa
  (`additional_attributes.meta_ads_comment_tapped_at`, `ComentariosIa::JanelaDoToque`), e a equipe pode responder por ali.
- Sem o botão, a mensagem da pessoa é do caminho ou do agente, nunca dos dois. Quem decide é o
  `Crm::MetaAdsCommentReplyListener`, quando ela é gravada: a que o caminho responde leva `meta_ads_comment_path_id` em
  `additional_attributes`, e o agente de IA, o robô da caixa e a Atribuição a deixam passar. Depois do "ainda não vi você", e
  enquanto outra mensagem é atendida, quem responde é o agente.
- O mesmo toque não é atendido duas vezes (id da Meta), e dois ao mesmo tempo viram um. Quem já recebeu não recebe de novo.
- Se o processo cai no meio do toque, o mesmo job volta e continua de onde parou (`working_by`). Se ele caiu durante uma
  chamada à Meta (`sending_at`), a mensagem pode ter saído: nada vai de novo, e a conversa passa à equipe.
- Um erro nosso no primeiro privado não prende a pessoa: antes da chamada à Meta, as reservas saem e o job tenta de novo;
  depois dela, a equipe recebe a conversa para conferir, sem segundo envio.
- Cuidado pausado, sem o privado ou sem a flag: o toque vira mensagem comum, para nada sumir.
- Para saber quem segue, a leitura é `is_user_follow_business` no perfil da pessoa, que a Meta só libera depois de ela falar
  com a caixa (o toque ou a resposta).

**O que só um envio de verdade prova:** a Meta aceitar o modelo com botão no primeiro privado do Instagram, e o arquivo
aparecer dentro da conversa.

**Se uma pessoa disser que tocou e nada veio:** abrir a conversa dela na caixa. O toque está lá como atividade; se a Meta
recusou a entrega, a linha seguinte diz, e a conversa está aberta com a equipe. Sem a atividade do toque, ele não chegou aqui:
conferir o `messaging_postbacks` no painel do app.
