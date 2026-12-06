# WAHA 2026.11.1 + patch c2y-rich-11 (autonom-ia2/chat#3419, motivo da queda no painel)

Este pacote é só código e build local. Não houve deploy nem contato com os motores de produção. A troca tem OK próprio, motor por motor, e uma ordem fixa: **primeiro a env do painel** (`WAHA_STATUS_WEBHOOK_HMAC_KEY`, que o painel do #3438 já sabe ler), **depois a imagem com as envs do motor**. Vale só para os motores das caixas WAHA comuns (wa-autonomia e wa-hub); Em d.ia e Groups ficam de fora.

- **Base:** a mesma da c2y-rich-7 a -10. Tag `2026.11.1` (`985aa2de`), imagem aberta pelo digest `21fe3a3b…9b76`. Sem migração e sem tabela nova.
- **Patch:** `waha-2026.11.1-c2y-rich.patch`, 118 arquivos, sha256 `e6ea33ce…72df`. É a c2y-rich-10 final (WAHA `96b75e9`) mais o commit `feba70b`.
- **Overlay:** os mesmos 76 arquivos de runtime da c2y-rich-10 (150 com os `.map`). Mudam 4: `c2y7.failed.js`, `session.gows.core.js`, `version.js` e `environment.dto.js`.
- **`/api/server/version`:** `autonomia.patch = 'c2y-rich-11'` e `autonomia.failed_reason`, que é `true` só com `C2Y_FAILED_EVENTS=true`.

## O que entra

| Item | O que muda |
|---|---|
| **`C2Y_FAILED_EVENTS`** (env do motor). A mitigação da c2y-rich-7 (`TemporaryBan`, `ClientOutdated`, `ConnectFailure`, `CATRefreshError` e `StreamReplaced` só iam para o log) vira uma env. | Com `true`, os cinco voltam a pôr a sessão em FAILED, como na 2026.11.1 original. Todo motivo de FAILED, o `LoggedOut` também, leva só `event`, `code`, `expireSeconds` e `reason` em `payload.data.reason` do `session.status`. Nada de JID, nome, `Message` ou `Raw` do whatsmeow, nem no log. Sem a env, ou com qualquer outro valor (`1`, `TRUE`, `yes`), o motor fica igual à c2y-rich-10. |
| **Webhook global do motor** (`WHATSAPP_HOOK_URL`, `WHATSAPP_HOOK_EVENTS=session.status`, `WHATSAPP_HOOK_HMAC_KEY`). Já existe no WAHA (`modules/waha-webhook/webhook.config.ts`); a imagem não muda nada nele. | O motor manda o estado de todas as sessões a `https://<painel>/webhooks/waha_status`, assinado com HMAC-SHA512 do corpo em `X-Webhook-Hmac`, sem mexer na configuração de nenhuma sessão (mudar a configuração reinicia a sessão). O painel lê o motivo e diz "bloqueado até tal hora", "problema nosso" ou "login perdido". O corpo também traz `me` (o número da sessão), como todo webhook do WAHA; o painel não o põe em log. |

O valor de `WHATSAPP_HOOK_HMAC_KEY` é o mesmo da `WAHA_STATUS_WEBHOOK_HMAC_KEY` do painel. Fica com o Rodrigo e não passa pelo chat nem pelo GitHub. Trocar a chave é sempre nos dois lados na mesma janela, painel primeiro: com chaves diferentes o painel responde 401, o motor tenta cada `session.status` 15 vezes (2 s entre elas), e a tela volta ao QR Code de sempre.

## Validação (M2)

- `tsc --noEmit`: 0 erros. Suíte unit: **76 suítes, 1039 testes, 0 falhas** (2 pulados). `prettier` e `oxlint` limpos nos arquivos tocados (o `session.gows.core.ts` já vinha fora do `prettier` desde o upstream).
- Teste novo em `core/engines/gows/c2y7.failed.test.ts`:
  - com a flag desligada (sem env, vazio, `false`, `1`, `TRUE`, `yes`), o comportamento da c2y-rich-10;
  - com `true`, os eventos do pedido (`TemporaryBan` 102 com 4 h, `ConnectFailure` 402 e 401, `ClientOutdated` e `LoggedOut`), mais `CATRefreshError` e `StreamReplaced`, passam pelos handlers reais do GOWS. O corpo do webhook, montado pelo mesmo `populateSessionInfo` que o `WebhookPlugin` usa, traz `payload.status: "FAILED"` e só os quatro campos do motivo, sem número, JID ou nome. O log também.
- Mutação: 9 mutantes, **0 sobreviventes**: a flag aceitando qualquer valor, ou maiúsculas; o motivo sempre cru; o motivo sempre saneado; a mitigação ignorando a flag; o código errado; um handler com o motivo cru (`ConnectFailure` e `LoggedOut`); e o motivo sem os dados do evento.
- **Imagem final:** `autonomia-waha-c2y-rich:2026.11.1-c2y-rich-11`, ID `f1085d52…23e0`, tar sha256 `f255d72a…43ac` (757100032 bytes), label `autonomia.issue=chat#3419`, 29 camadas (base 28 + 1), 150 arquivos numa camada.
- **Smoke emulado** (sem rede, sem volume, chave descartável), duas vezes. Sem a env: responde em 16 s com `failed_reason: false`, e o motivo sai como na c2y-rich-10. Com `C2Y_FAILED_EVENTS=true`: `failed_reason: true` e o motivo sai saneado. Nos dois: 401 sem chave, a chave não aparece no log, sem erro.
- **Prova ao vivo com o número de teste** (M2, receptor local com chave de teste, que confere como o `Webhooks::WahaStatusController`: HMAC-SHA512 do corpo cru em tempo constante, janela de 5 minutos, id repetido):
  - (a) STARTING e WORKING chegam assinados e são aceitos. O receptor recusa assinatura errada e carimbo de 6 minutos atrás (401);
  - (b) os cinco eventos do pedido, injetados no motor por um preload de teste montado só no container da prova (pelo `local$` da sessão, o mesmo caminho dos eventos do GOWS): cada um vira FAILED com o motivo saneado (`{"event":"TemporaryBan","code":102,"expireSeconds":14400}`, `{"event":"ConnectFailure","reason":402}`, `{"event":"ConnectFailure","reason":401}`, `{"event":"ClientOutdated"}`, `{"event":"LoggedOut","reason":401}`). As 5 linhas de FAILED no log do motor não têm o número real nem o JID falso do evento;
  - (c) **depois do FAILED, `POST /api/sessions/<sessão>/restart` volta a WORKING em 3 s, sem QR Code** (STOPPED → STARTING → WORKING, tudo pelo webhook).
- **Ensaio da troca** num serviço Swarm descartável, com rede interna e um receptor no papel do painel. O `antes11` recusou sem o tar de volta, sem o arquivo da chave, com o arquivo em modo 644 e com uma chave diferente da do painel (a sonda deu 401). Com a chave certa, a sonda deu 200. A troca (imagem e quatro envs num só update) subiu em 19 s, com a versão certa (`failed_reason: true`); o receptor recebeu os `session.status` assinados, e as sessões ficaram saudáveis. Com a imagem da c2y-rich-10 apagada do host, a volta a carregou do tar, tirou as quatro envs e ficou saudável. Os scripts também recusaram rodar sem `--go`, trocar duas vezes e usar uma imagem no lugar da outra.

## Volta

`C2Y_FAILED_EVENTS` e as três `WHATSAPP_HOOK_*` saem, e a imagem volta para a c2y-rich-10. Mesma base e nenhuma tabela nova. O painel fica sem motivo e mostra o QR Code de sempre.

## Não validado

- Smoke num host amd64 de verdade.
- O painel real recebendo o webhook: a prova usou um receptor que confere do mesmo jeito. A sonda do roteiro (`antes11.sh`) confere o painel real antes da troca.
- Se o login sobrevive a um `TemporaryBan` real, e o nome do botão de pedir análise no celular: nenhum número de verdade foi banido.
- Um FAILED de verdade vindo do WhatsApp: a prova injeta o evento do whatsmeow no motor; o caminho daí em diante é o real.
- A unidade de `TemporaryBan.Expire`. O motor trata como nanossegundos (o `time.Duration` do whatsmeow em JSON) e divide por 1e9; a prova usou um evento montado com a mesma suposição. Se o GOWS mandar em outra unidade, o `expireSeconds` sai errado ou some, e a tela mostra o prazo errado do bloqueio. Conferir no primeiro `TemporaryBan` real.

---

# WAHA 2026.11.1 + patch c2y-rich-10 (autonom-ia2/chat#3327, etapa 6 do #3325)

Este pacote é só código e build local. Não houve deploy nem contato com os motores de produção; a troca nos motores tem OK próprio, motor por motor. O painel não muda: nada novo para ligar antes.

- **Base:** a mesma da c2y-rich-7, -8 e -9. Tag `2026.11.1` (`985aa2de`), imagem aberta pelo digest `21fe3a3b…9b76`. Sem migração do `gows.db` e sem tabela nova: a volta para a c2y-rich-9 é **só a imagem**.
- **Patch:** `waha-2026.11.1-c2y-rich.patch`, 118 arquivos, sha256 `3fea1df1…61f8`. É a c2y-rich-9 final (WAHA `dbca6f6`) mais os itens abaixo.
- **Overlay:** 76 arquivos de runtime (48 alterados, contando os 2 YAML, e 28 novos), 150 com os `.map`. Em relação à c2y-rich-9, mudam 8 arquivos que ela já trazia (`base.js`, `message.any.js`, `message.edited.js`, `TextMessage.js`, `c2y8.options.js`, `version.js` e os 2 YAML) e entram 7: `ContactService.js`, `WhatsAppContactInfo.js`, `templates.js`, `engines.js`, `PhoneJidNormalizer.js` e os novos `c2y10.bot.js` e `c2y10.business.js`. O `c2y10.sample.js` só serve aos testes e fica fora da imagem.
- **`/api/server/version`:** `autonomia.patch = 'c2y-rich-10'`; as capacidades são as mesmas da c2y-rich-9.

## O que entra

| Item | O que muda no painel |
|---|---|
| **Mensagem de empresa só com botões de link** (`cta_url`). Formato real lido no GOWS: `templateMessage.Format.InteractiveMessageTemplate` com `NativeFlowMessage.buttons` e o corpo vazio no `body` do evento. | Antes virava "mensagem não suportada" e o texto se perdia. Agora chega como mensagem comum: o texto (cabeçalho, corpo e rodapé) e, no fim, uma linha por link (`<rótulo>: <url>`). Link não é opção, então não há `waha_options`. Se houver qualquer outro botão junto (resposta rápida, Pix) ou mídia no cabeçalho (banner), nada muda: a mídia não some num texto. |
| **Contato sem telefone válido** (falha 422 "Phone number should be in e164 format"). | Antes o conector montava `+<dígitos>` de qualquer JID; com mais de 15 dígitos, zero na frente ou letra, o painel recusava e a mensagem se perdia depois de 3 tentativas. Agora só vai `phone_number` E.164 válido (conferido sem regex); sem ele, o contato entra pelo `identifier` (o chat id), como o `@lid` sem número, e a busca por telefone não roda. |
| **Assistente de IA do WhatsApp** (Meta AI e a IA de empresas, JID `<dígitos>@bot`). Causa raiz do 422 acima: o `toCusFormat` do WAHA não conhece `@bot` e o transforma num falso `<dígitos>@c.us`. | A conversa usa o JID real `@bot` (`Info.Chat` do GOWS), com contato próprio: "Assistente de IA do WhatsApp". Sem telefone, sem foto, nunca os dígitos. O motor não tem contato para um JID `@bot` (o `getContact` passa pelo `toJID`, que o vira telefone), então o nome é o rótulo; a importação de histórico (c2y-rich-9) dá o mesmo nome. O conteúdo da IA (`richResponseMessage`) chega como "mensagem não suportada", como qualquer formato não lido. |
| **Edição sem texto não cria nada.** A IA manda cada resposta em pedaços, como edições de corpo vazio. | O painel já ignorava edição sem texto, mas o conector criava uma bolha só com "✏️ Editado no WhatsApp". Agora não cria. A mensagem original fica como está. |

## O que fica de fora

- **Lista e botões de resposta de empresa** (`buttonsMessage`, `templateMessage` com `quickReplyButton`, native flow `quick_reply` e `single_select`). Continuam como hoje, como texto. Nenhuma mensagem real desses formatos foi vista: a resposta da operadora testada já chegou como texto puro no motor, e as opções que o celular mostrou eram da IA. O encaixe está pronto (`BusinessOptionsOf` em `c2y10.business.ts`, ainda devolvendo `null`), com o teste que passa cada amostra real pelo `MessageAnyHandler`. Entra quando houver uma amostra real.
- **Ligar a conversa da IA à conversa da empresa, o texto da IA e as opções dela** (#3435). Numa leitura real, nenhum campo da mensagem do `@bot` aponta para a conversa da empresa (`MsgMetaInfo.TargetID`, `MsgBotInfo.EditTargetID`, o LID da edição e o `key.ID` não batem com nada dela). Por isso a atendente vê duas conversas, e a da IA tem um nome que diz de onde veio.

## Validação (M2)

- `tsc --noEmit`: 0 erros. Suíte unit: **76 suítes, 1025 testes, 0 falhas** (2 pulados). O e2e `auth.test.ts` precisa de um WAHA em `:3000` e fica fora, como nas imagens anteriores.
- Testes novos:
  - `consumers/waha/c2y10.business.test.ts`: a amostra real (estrutura lida, textos trocados) pelo `MessageAnyHandler`; o formato do Baileys sem o nível `format`; só links sem texto; banner (`header.media`, `header.imageMessage`, `hasMediaAttachment`, `hasMedia`) fica de fora; link junto de resposta rápida; Pix; JSON inválido;
  - `contacts/c2y10.contact.test.ts` e `core/utils/PhoneJidNormalizer.test.ts`: JID válido dá telefone; inválido vai pelo identifier; `@lid` com PN inválido também;
  - `contacts/c2y10.bot.test.ts`: o chat id real do `@bot` (sem o sufixo de aparelho), o nome em pt-BR e en-US (também o da importação de histórico), sem telefone, sem foto e sem consultar o motor;
  - `consumers/waha/c2y10.edited.test.ts`: edição vazia, só espaços, ausente ou nula não manda nada; com texto, segue como antes;
  - `consumers/waha/c2y10.mapping.test.ts`: citação, reação e edição buscam a mensagem original na mesma forma de chat id em que ela foi gravada (`@bot` → `@c.us`; telefone, `@lid` e grupo sem mudança).
- Mutação: 31 mutantes, **0 sobreviventes** (7 no E.164, 7 no link de empresa, 7 no `@bot`, 3 na edição vazia, 6 nos consertos da revisão, 1 no conserto do `/code-review`).
- O dist foi compilado da árvore do commit (conferida blob a blob no M2). Os arquivos da c2y-rich-9 que a etapa 6 não toca têm o mesmo hash dela.
- **Imagem final:** `autonomia-waha-c2y-rich:2026.11.1-c2y-rich-10`, ID `2386778f…4c43`, tar sha256 `926c2fb8…62d7` (757099520 bytes), label `autonomia.issue=chat#3327`, 29 camadas (base 28 + 1).
  - Passo 1 ok: os originais da base batem com o "antes".
  - 150 arquivos numa camada.
  - Smoke emulado (sem rede, sem volume, chave descartável): responde em 16 s com o bloco `autonomia` da c2y-rich-10, dá 401 sem chave, a chave não aparece no log e não há erro. As três peças novas, carregadas do dist da própria imagem, respondem certo (link, E.164 de 16 dígitos recusado, chat do `@bot`).
- **Ensaio da troca** num serviço Swarm descartável: c2y-rich-9 → c2y-rich-10 em 20 s, versão certa, sessões saudáveis; volta para a c2y-rich-9, saudável. Os scripts recusam rodar sem `--go`, com a c2y-rich-9 no lugar da nova e com a nova no lugar da de volta.

- **Revisão independente** (leitura do código). Consertado nesta imagem:
  - banner (mídia no cabeçalho) com botão de link virava só texto e a mídia sumia sem aviso;
  - o nome do contato da IA nunca vinha do motor (o `getContact` de um `@bot` consulta um telefone), e a importação de histórico o criava sem nome.
  Fica registrado na #3435: responder pelo painel na conversa da IA manda para `<dígitos>@s.whatsapp.net` (o `toJID` não conhece `@bot`), como já acontecia antes desta imagem; o recibo de apagar usa o `from` e não o JID `@bot` para a trava por conversa, sem perda de mapeamento.

- **`/code-review high`** (revisora oficial). Consertado nesta imagem: na conversa da IA, citação, reação e edição feitas no celular buscavam a mensagem original pela chave `<dígitos>@bot`, mas ela é gravada como `<dígitos>@c.us`. A mensagem chegava sem o vínculo com a original. Agora a busca usa a mesma conversão da gravação (`findReplyToMapping` em `base.ts`). Os outros achados são menores e ficam como estão: o cabeçalho com `jpegThumbnail` vazio contaria como mídia (sem amostra real assim); o encaixe de lista e botões (`BusinessOptionsOf`) é código que ainda não roda, de propósito; o nome da IA só existe em pt-BR e en-US, os idiomas do chat2you.

## Volta: só a imagem

Mesma base e nenhuma tabela nova. A c2y-rich-10 só muda o JS do conector.

## Não validado

- Smoke num host amd64 de verdade.
- O painel real com uma mensagem nova da IA ou de empresa com link: não há como gerar uma sem mandar mensagem a terceiros. A conferência fica para depois da troca, numa caixa interna.
- Responder ao assistente de IA pelo painel (#3435).

---

# WAHA 2026.11.1 + patch c2y-rich-9 (autonom-ia2/chat#3326, etapa 5 do #3325)

Este pacote é só código e build local. Não houve deploy nem contato com os motores de produção; a troca nos motores tem OK próprio, motor por motor.

**Antes de qualquer motor:** o painel precisa estar com a trava por caixa no ar (#3424, `trazer_conversas_liberada`, desligada por padrão). Sem ela, a opção de trazer apareceria em toda caixa servida por um motor que declara `history_import`.

- **Base:** a mesma da c2y-rich-7 e da c2y-rich-8. Tag `2026.11.1` (`985aa2de`), imagem aberta pelo digest `21fe3a3b…9b76`. O binário GOWS não muda, não há migração do `gows.db` e não há tabela nova no motor: a volta é **só a imagem**.
- **Patch:** `waha-2026.11.1-c2y-rich.patch`, 104 arquivos, sha256 `b03904a6…9280`. É a c2y-rich-8 final (WAHA `c174359`) mais a etapa 5.
- **Overlay:** 69 arquivos de runtime (43 alterados, contando os 2 YAML, e 26 novos), 136 com os `.map`. Em relação à c2y-rich-8, mudam 8 arquivos que ela já trazia e entram 7: os novos `c2y9.consumers.js`, `c2y9.engine.js`, `c2y9.events.js` e `c2y9.history.js`, e o mapeamento (`ChatwootMessageRepository.js`, `MessageMappingRepository.js`, `MessageMappingService.js`). Os arquivos da c2y-rich-8 que a etapa 5 não toca têm o mesmo hash dela.
- **`/api/server/version`:** `autonomia.patch = 'c2y-rich-9'`, com `history_import: true` a mais.

## O que entra

| Item | Motor | Painel |
|---|---|---|
| **Etapa 5: trazer as conversas do período desconectado** (#3326) | Dois eventos novos da caixa, assinados como os `c2y_*` de hoje: `c2y_history_pull` e `c2y_history_forget`. O pull lê o período no banco do GOWS (inclusive o que veio pelo HistorySync), em ordem de data e id, paginado. Grupo só com `groups: true`; status, `@broadcast` e `@newsletter` ficam fora. Entrega uma mensagem por vez nas rotas do conector (`…/trazidas/:id/mensagens`, multipart com `message_content` e os arquivos), espera o `esperar_ms` que o painel pede, tenta de novo em 5xx (1 s, 2 s…, com teto), para em 4xx e para sem `fim` em `continuar: false`. Fecha com `fim` (`done`/`stopped`/`failed`, contagens `failed` e `already_there`). Grava o mapeamento de cada mensagem criada, como o caminho ao vivo: trazer de novo pula o que já está lá, e recibo, reação e apagar acham a mensagem depois. O `forget` apaga o mapeamento das mensagens que o painel indicar. Contato com `chat_id`, `jid`, `lid`, telefone e nome; o grupo leva o mesmo nome do caminho ao vivo ("<assunto> (Grupo)"). Arquivo acima de `max_file_bytes` vai como `media_missing`. | A trava por caixa (#3424) e as rotas do conector do contrato do épico. |

## O que fica de fora

- **`source_id` no pacote.** A deduplicação contra o que já entrou ao vivo é o `id` por extenso (o mesmo `buildMessageId` do conector) e o mapeamento do motor; o painel casa as formas do id do lado dele.
- **Mídia sem legenda em grupo** chega sem a linha do participante: o arquivo vai, mas sem "quem mandou" no texto. Igual ao que o caminho ao vivo faz com mídia sem legenda.
- **Desligar a trava não para uma importação já em andamento.** A trava só esconde a opção de trazer; o motor termina o que começou. Parar no meio é o `continuar: false` do painel.
- **Mais de 1.000 linhas seguidas que não são mensagem** (reação, voto, apagar, editar, chave de grupo) logo depois de uma página vazia encerram a leitura ali. O GOWS descarta essas linhas depois de paginar, e o motor não vê a contagem bruta; a leitura adiante de 1.000 linhas é o limite. No banco do número de teste são 70 dessas linhas em 1.071.
- **Da revisão independente, sem conserto nesta imagem:** o mesmo pull repetido dentro da janela da assinatura roda duas vezes em paralelo (o painel responde `ja_existia` às repetidas, e o segundo `fim` não muda nada); 408, 429 e 413 de proxy encerram a importação como qualquer 4xx, como manda o contrato; falha de banco no mapeamento vai como `engine_error`.

## Validação (M2)

- `tsc --noEmit`: 0 erros. Suíte unit: **71 suítes, 979 testes, 0 falhas** (2 pulados). O e2e `auth.test.ts` precisa de um WAHA em `:3000` e fica fora, como nas imagens anteriores.
- Testes novos: `consumers/inbox/c2y9.history.test.ts` (regras, leitura, entrega, ritmo, retomada, mapeamento), `c2y9.builder.test.ts`, `c2y9.consumers.test.ts` (o app certo, caixa e conta de outro ignoradas) e `c2y9.engine.test.ts` (o contato, com o nome do grupo).
- Mutação: 34 mutantes, **0 sobreviventes**. Os 5 dos consertos da revisão: sem a leitura adiante, deslocamento pelo que voltou, sem conferir a sessão na mídia, a parada engolida e a leitura sem prazo. Os 29 anteriores: 21 nas regras e na entrega (`c2y9.history.ts`, mapeamento e rota), 4 no consumidor (token e url do app, caixa, conta, `forget`) e 4 no contato (nome do grupo, id nunca como nome, falha na busca, uma busca por conversa). O mutante "newsletter fora" o script não aplica, porque o texto não é único; aplicado à mão, morre.
- **Prova com o número de teste pareado** (06/12, M2, nunca número de cliente). Motor c2y-rich-9 sobre o volume da c2y-rich-8, `WORKING` em 4 s sem QR; painel falso no M2 com o contrato do épico; mensagens reais mandadas do celular para o número de teste, inclusive num grupo de teste. Nada saiu do M2, e o registro do painel falso ficou só lá.
  - **Rodada A, período sem grupo:** 10 mensagens em ordem, nenhum id repetido, 2 conversas `@lid`, 1 `from_me`, imagem, áudio e PDF como arquivo, citação achada no mapeamento, localização com `waha_location`, todos os contatos com nome, `jid`, `lid` e telefone. `fim` `done`, `failed 0`.
  - **Rodada B, com grupos:** as 2 do grupo (texto com o participante e a foto como arquivo); as 10 já trazidas contaram como `already_there`. O grupo chegou **sem nome**: corrigido nesta imagem.
  - **Rodada C, imagem final:** 12 mensagens, 3 conversas, o grupo com o assunto dele seguido de "(Grupo)".
  - **D, reentrega:** `forget` de 2 e trazer de novo: voltaram só as 2, as outras 10 como `already_there`.
  - **E, painel fora:** duas respostas 503; nova tentativa em 1 s e em 2 s, entregue na terceira, `fim` sem falha.
  - **F, painel encerra:** 422 com `continuar: false` depois da primeira: parou ali, sem `fim`.
  - **G, retomar:** `after` com a última entregue: trouxe só as que faltavam, nada de antes do ponto.
  - **H, ritmo:** `esperar_ms` 1500 respeitado entre as entregas e antes do `fim`.
  - **I, `ja_existia`:** o painel respondeu que já tinha uma mensagem que o motor esquecera; o motor refez o mapeamento, e o pull seguinte não mandou nada.
  - Intervalo entre entregas sem `esperar_ms` do painel (100 ms): mediana 185 ms, com arquivo.
  - **Histórico inteiro, com a imagem final** (depois dos consertos da revisão): de maio a dezembro, com grupos. Uma leitura numa página só conta 849 mensagens; a importação, em 9 páginas, entregou as **849**, em ordem, sem id repetido, de 26 conversas (312 `@lid`, 447 de grupo, 90 `@c.us`). Vieram 43 citações, todas achadas, e 36 mídias antigas já expiradas no WhatsApp (410) foram como `media_missing`, sem travar a fila. `fim` `done`, `failed 0`. Levou 33 min, a maior parte nas tentativas de baixar mídia expirada.
- **Revisão independente** (leitura do código contra o contrato). Consertado nesta imagem:
  - o GOWS pagina as linhas guardadas e só depois descarta reação, voto, apagar, editar e chave de grupo (o banco do número de teste tem 70 dessas em 1.071). O deslocamento contava só o que voltava, o que relia mensagens, e uma página inteira de descartadas encerrava a importação como `done`. Agora ele anda pelas linhas, e uma página vazia só é o fim quando a leitura adiante também vem vazia;
  - a sessão que cai enquanto o arquivo é buscado parava tarde: as mensagens seguintes da página iam sem arquivo e ficavam mapeadas, perdidas para sempre. Agora a rodada para ali como `session_disconnected`;
  - o log de mensagem não montada levava o id, que traz o telefone;
  - a leitura de cada página não tinha prazo.
- **Imagem final:** `autonomia-waha-c2y-rich:2026.11.1-c2y-rich-9`, ID `e1419f9d…11f9`, tar sha256 `0164d1d9…258f`, label `autonomia.issue=chat#3326`, 29 camadas (base 28 + 1).
  - Passo 1 ok: os originais da base batem com o "antes".
  - 136 arquivos numa camada.
  - Smoke emulado (sem rede, sem volume, chave descartável): responde em 16 s com o bloco `autonomia` da c2y-rich-9, dá 401 sem chave, a chave não aparece no log e não há erro.

## Volta: só a imagem

Mesma base e nenhuma tabela nova. No M2, c2y-rich-8 → c2y-rich-9 sobre o mesmo volume voltou `WORKING` em 4 s, sem QR. O mapeamento gravado pela importação usa a tabela que já existe; a c2y-rich-8 o lê como lê o do caminho ao vivo.

## Não validado

- Smoke num host amd64 de verdade.
- O painel real: a prova usou o painel falso. A ponta a ponta (a opção na tela, as mensagens na conversa, o `ja_existia` contra o que entrou ao vivo) é o teste do Rodrigo depois da troca, numa caixa interna com a trava ligada só nela.
- Mídia antiga com link expirado, citação de mensagem fora do painel, `run` antigo, sessão que cai no meio e período com milhares de mensagens: só nos testes, com o motor e o painel falsos. O período real tinha 12 mensagens.

---

# WAHA 2026.11.1 + patch c2y-rich-8 (autonom-ia2/chat#3325, #3421)

Este pacote é só código e build local. Não houve deploy nem contato com os motores de produção; a troca nos motores tem OK próprio, motor por motor.

- **Base:** a mesma da c2y-rich-7. São a mesma tag `2026.11.1` (`985aa2de`) e a mesma imagem aberta, pelo digest `21fe3a3b…9b76`. O binário GOWS não muda e não há migração do `gows.db`: a volta para a c2y-rich-7 é **só a imagem** (abaixo).
- **Patch:** `waha-2026.11.1-c2y-rich.patch`, 91 arquivos, sha256 `1418149a…d7d8`. É a c2y-rich-7 mais os três itens abaixo.
- **Overlay:** 62 arquivos de runtime (40 alterados, contando os 2 YAML, e 22 novos), 122 com os `.map`. Em relação à c2y-rich-7, mudam 12 arquivos de runtime e entram 4 novos: `read_on_device.js`, `c2y.deviceread.js`, `c2y.revoke.js` e `c2y8.options.js`.
- **`/api/server/version`:** `autonomia.patch = 'c2y-rich-8'`, com `device_read: true` a mais.

## O que entra

| Item | Motor | Painel |
|---|---|---|
| **Etapa 7: leitura no celular** (#2246) | O recibo de leitura de uma conversa 1:1 vindo de um aparelho meu vira um evento interno; o conector manda `c2y_read_on_device=<aparelho>` no PATCH da mensagem recebida mais nova. É o porte da branch da 9.2, já revisada. | No ar (#3365). Só conta o aparelho 0, com a chave `leitura_no_celular` da conta e o motor declarando `device_read`. |
| **Etapa 6: lista recebida, parcial** (#3327) | Uma `listMessage` recebida leva `waha_options` `{kind:'list', button, sections[{title, options[{id,title,description}]}]}`. O texto continua igual. O GOWS preenche o `body` da lista (título, descrição e rodapé), então quem a pega é o `TextMessage`, e é ele que junta as opções; o `ListMessage` junta quando o `body` vem vazio. Os nomes `rowID` (GOWS) e `rowId` (Baileys) são lidos. | No ar (#3348). Só com `whatsapp_rich_native` e só em mensagem recebida. |
| **#3421: apagar mensagem própria de grupo** | `deleteMessage` com `fromMe` manda `sender ''` (mensagem minha, como o whatsmeow pede); mensagem de outra pessoa mantém o participante. | nada |

## O que fica de fora

- **Botões (`buttonsMessage`) e a lista nova de empresa (`interactiveMessage` native flow `single_select`/`quick_reply`).** Continuam como hoje: chegam só como texto. Não há amostra real, e a lista real mostrou que o formato do GOWS difere do que se suporia (`rowID`). Por isso não entra conversor montado à mão. A etapa 6 do épico fica **parcial** até chegar uma mensagem real de robô de empresa. O `send-buttons` do GOWS responde 501, então o motor não consegue gerar a amostra sozinho.
- **Etapa 5 (trazer o período):** vai na c2y-rich-9, com a trava por caixa no painel.

## Validação (M2)

- `tsc --noEmit`: 0 erros. Suíte unit: **65 suítes, 912 testes, 0 falhas** (2 pulados).
- Testes novos:
  - `core/engines/gows/c2y.revoke.test.ts`;
  - `consumers/waha/read_on_device.test.ts` e `core/engines/gows/c2y.deviceread.test.ts`, os da 9.2;
  - `messages/to/chatwoot/c2y8.options.test.ts`, com a lista real recebida no M2;
  - `consumers/waha/c2y8.list.test.ts`: a lista real pelo `MessageAnyHandler`, com o `body` preenchido como o GOWS guarda. Esse caso escapou na primeira versão, que testava só o `ListMessage`; quem achou foi a sessão da c2y-rich-9, com a lista real no fluxo inteiro.
- Mutação:
  - sem o conserto da #3421, 2 testes caem;
  - sem a leitura de `rowID`, 3 testes caem;
  - sem as opções no `TextMessage`, 2 testes do fluxo inteiro caem.
- **Prova com o número de teste pareado** (06/12, M2, nunca número de cliente; os eventos crus ficaram só no M2 e foram apagados):
  - **lista:** chegou como `listMessage`, igual em `message`, `message.any` e no evento cru, com `rowID`/`buttonText`/`footerText` e `listType: 1`. Esse formato é o do teste;
  - **leitura:** abrir a conversa 1:1 no celular gerou o recibo `read` com `IsFromMe`, conversa `@lid` e remetente `@lid` sem número de aparelho (aparelho 0). O filtro da própria imagem aceitou: `{ids:[3], device:'0'}`;
  - **apagar em grupo `lid`:**
    - Pela API, com o id devolvido (participante `@c.us`) e com o participante trocado pelo meu `@lid` (o formato do eco do celular), as duas imagens mandaram o mesmo pedido: `protocolMessage.key {fromMe: true, ID}`, sem participante, HTTP 200, `message.revoked`.
    - Ou seja, neste GOWS o lado Go já reconhece o meu `@lid` como "eu", e **o defeito da #3421 não se reproduz**.
    - O conserto fica como garantia explícita: a saída é idêntica, e ele não depende da comparação do lado Go.
    - O caso real "enviada pelo celular" não foi feito, porque não houve quem digitasse no celular de teste.
- **Imagem final:** `autonomia-waha-c2y-rich:2026.11.1-c2y-rich-8`, ID `5cf936a1…0089`, tar sha256 `716e923b…54a6`, label `autonomia.issue=chat#3325`.
  - Passo 1 ok: os originais da base batem com o "antes".
  - 122 arquivos numa camada.
  - Smoke emulado (sem rede, sem volume, chave descartável): responde em 17 s com o bloco `autonomia` da c2y-rich-8, dá 401 sem chave, a chave não aparece no log e não há erro.

## Volta: só a imagem

Com a sessão pareada no M2, a sequência c2y-rich-8 → c2y-rich-7 → c2y-rich-8 sobre o mesmo volume voltou `WORKING` em 4 s, sem QR, todas as vezes. É a mesma base, sem migração. Mesmo assim, a troca guarda a cópia fria do volume como sempre.

## Não validado

- Smoke num host amd64 de verdade.
- O caminho inteiro até o painel (PATCH da leitura, `waha_options` gravada). O painel recebe isso com specs próprios; a ponta a ponta é o teste do Rodrigo depois da troca, numa caixa interna.
- Lista e botões de robô de empresa (fora desta imagem).

---

# WAHA 2026.11.1 + patch c2y-rich-7 (autonom-ia2/chat#2411)

Este pacote é só código e build local. Não houve deploy nem contato com os motores de produção. A imagem final foi montada no M2 sobre a base aberta fixada (abaixo); a troca nos motores tem OK próprio.

- **Base do patch:** WAHA tag `2026.11.1` = commit `985aa2de9cadd2eb9320418b669da98ed69fba30`. A 2026.10.1 foi pulada.
- **Patch:** `waha-2026.11.1-c2y-rich.patch`, 81 arquivos. Passa em `git apply --check` sobre a tag limpa. O sha256 está em `git hash-object`/`shasum` do próprio arquivo e na label `autonomia.patch-sha256` da imagem.
- **Sem mudança de comportamento para o painel.** É a c2y-rich-5 portada, com:
  - conflitos resolvidos: o gancho `afterMessageCreated` da 11.1 fica junto dos ganchos c2y em `base.ts` e `message.any.ts`; o SDK do Chatwoot foi renomeado de `@figuro/chatwoot-sdk` para `@devlikeapro/chatwoot-sdk` em 3 arquivos;
  - **`markAsReadOnPhoneReply` desligado por padrão.** A 11.1 (#2385) liga por padrão em todas as caixas, e a resposta pelo celular marcaria a conversa inteira como lida. O painel decide a leitura (#2202/#2246). A caixa que pedir ainda pode ligar;
  - **tag de membro fora do texto.** A 10.1 escreve a tag do membro do grupo no cabeçalho do grupo e no eco do celular. O painel lê o cabeçalho sozinho, e a tag chegaria à IA (`C2Y_MEMBER_TAGS = false`);
  - **status de grupo nunca vira mensagem.** A 11.1 marca com `isGroupStatus` o status postado num grupo. O binário GOWS é fechado, então não dá para provar que a entrega é igual à da 9.2. O painel não tem lugar para isso, e ele não pode abrir nem escrever em conversa de grupo. O conector pula pelo campo e pelo invólucro do topo ou de mensagem temporária (`consumers/waha/c2y7.ts`); a resposta que cita um status de grupo continua mensagem. Observação, sem código: uma reação ou edição que aponte para um status pulado não acharia a mensagem no painel; não há prova de que o GOWS mande isso;
  - **FAILED só no logout (mitigação, sai com a #3419).** A 10.1 (#2318) passou banimento temporário, cliente desatualizado, falha de conexão, erro de CAT e conexão substituída a `FAILED`. O painel lê `FAILED` como login perdido e geraria QR para um número que o QR não conserta, e o GET da sessão não traz o motivo. Esses cinco só vão para o log (nome do evento e códigos numéricos, sem número, nome nem JID) e o status segue como na 9.2. `LoggedOut` continua `FAILED` (`C2Y_FAILED_EVENTS = false` em `core/engines/gows/c2y7.failed.ts`).
- **Overlay:** 57 arquivos de runtime (39 alterados e 18 novos; entram `di/DIContainer.js`, `consumers/waha/c2y7.js` e `core/engines/gows/c2y7.failed.js`), 112 com os `.map`. A tabela "antes/depois" está no script e em `dist-sha256.txt`.
- **Base: a imagem aberta, fixada por digest.** A WAHA Plus deixou de ser uma imagem separada: o README oficial do devlikeapro/waha (linha 56) diz que todas as funções Plus estão na imagem principal, "Plus is now Core" desde a 2026.6. A base 9.2 Plus de hoje já era o Core com subclasses vazias (`dist/plus`: manager, sessão GOWS e auth estendem as classes do Core sem mudar nada). A base agora é `devlikeapro/waha@sha256:21fe3a3be3f500764ab7705609ad045e147845726423e896a90f7ba4ca179b76` (gows-2026.11.1), e o script recusa qualquer outra. O `tier` responde `CORE` porque a pasta `dist/plus` não existe mais; o painel não lê o `tier`.
- **`/api/server/version`:** `autonomia.patch = 'c2y-rich-7'`, mesmas capacidades da c2y-rich-5. O nome `c2y-rich-6` ficou com o porte da 2026.10.1, que foi construído e roda num motor de teste.

## Validação (M2)

- `tsc --noEmit`: 0 erros nos dois (tag limpa e com patch). `yarn build`: ok.
- Suíte unit com o patch: **60 suítes, 828 testes, 0 falhas** (2 pulados). Tag limpa: 377 testes, 0 falhas.
- Testes novos: `di/c2y7.test.ts` (padrão do marca-como-lida), `consumers/waha/c2y7.tags.test.ts` (handler real com sessão que tem tag), `consumers/waha/c2y7.groupstatus.test.ts` (status de grupo pelo campo e pelo invólucro no formato real do GOWS, `_data.Message.groupStatusMessageV2.message`; a resposta que cita um status e a mensagem temporária normal NÃO são puladas) e `core/engines/gows/c2y7.failed.test.ts` (os cinco eventos injetados no handler real do GOWS não viram `FAILED`, o log não leva número, nome nem JID, e `LoggedOut` com o payload novo continua `FAILED`).
- Mutação: o padrão `true` derruba 2 testes; a tag ligada derruba 2; o filtro de status desligado derruba 4; o invólucro desligado derruba 3; procurar o status também dentro de `contextInfo` derruba 1; `C2Y_FAILED_EVENTS = true` derruba 7; filtrar `LoggedOut` por engano derruba 1.
- Imagem final montada no M2 em 05/12 com este script (`WAHA_C2Y_DIST_DIR`, smoke à parte): passo 1 ok (os 39 originais da base batem com o "antes"), 112 arquivos numa camada (base 28 + 1), `autonomia-waha-c2y-rich:2026.11.1-c2y-rich-7`, linux/amd64, label `autonomia.patch-sha256` igual ao sha256 do patch. Smoke emulado no colima (x86_64 emulado, `--network none`, sem volume, chave descartável): responde em 18 s com `"version":"2026.11.1"` e o bloco `autonomia` da c2y-rich-7, 401 sem chave, a chave não aparece no log.

## Volta: só a imagem NÃO basta

Teste isolado no M2 (sem rede, sessão nunca pareada):
1. a c2y-rich-5 cria a sessão;
2. a GOWS 2026.11.1 abre o mesmo volume e migra o `gows.db`;
3. a c2y-rich-5 recusa a sessão: `failed to migrate database: no migration found for version 10`.

Por isso a volta é sempre a imagem anterior **mais** a cópia fria do volume `/app/.sessions`, feita com o motor parado.

O banco do WAHA (lista de sessões, apps do Chatwoot, mapeamentos e migrations do conector) é `gows/waha.sqlite3`, **dentro do mesmo volume**. A 2026.9.2 e a 2026.11.1 não leem `WAHA_DATABASE_URL` (conferido no `dist` das imagens), então a cópia do volume cobre tudo. Se uma imagem futura passar a ler essa variável, ela abriria um banco vazio, e todas as sessões sumiriam. A troca precisa conferir isso antes.

Num Swarm descartável no M2, troca e volta completas (scale 0, tar + sha256, imagem nova; depois tar do estado novo, restauração e imagem anterior) terminaram com as mesmas sessões e sem erro de migração.

## Não validado

- Smoke num host amd64 de verdade (o do M2 é emulado).
- A volta com sessão pareada e trocando mensagens na imagem nova (as chaves giram a cada mensagem).
- Reação, edição, enquete e evento de verdade na 11.1. A suíte cobre o código; não houve aparelho.

# WAHA 2026.9.2 + patch c2y-rich-5 (autonom-ia2/chat#1709, rodada 2)

Este pacote é só código e build local. Não houve deploy, push nem contato com os motores de produção.

- Base do patch: WAHA tag `2026.9.2` = commit `90ba445a0e765701c8910f0fac08176250c3e0fd`.
- Patch: `waha-2026.9.2-c2y-rich.patch`, sha256 `228ee41a1f5b4abc5fb9bcbe8c4b569d87397c4f60522f1f98138317437fb011` (74 arquivos). É a c2y-rich-4 (3d) mais a c2y-rich-5 (abaixo). Passa em `git apply --check` sobre a tag limpa (`git archive 2026.9.2`), e a árvore `src` aplicada é idêntica à do checkout do M2 (`diff -r` vazio).
- Ficam **substituídas**, e não devem ir para deploy:
  - c2y-rich-4 (3d): patch `d9b2f90f…9b47`, imagem `…:2026.9.2-c2y-rich-4`, tarball `bc115ade…e8ac`. Guardada no M2 como `waha-2026.9.2-c2y-rich-3d.patch`, `build-waha-c2y-rich-4.sh` e `dist-sha256-4.txt`. **A imagem tem 130 camadas** (ver "Camadas", abaixo);
  - 3c: patch `aaea2496…d8e6`, imagem `…:2026.9.2-c2y-rich-3c` (128 camadas), tarball `9ac5f91e…448c`. Guardada no M2 como `waha-2026.9.2-c2y-rich-3c.patch`, `build-waha-c2y-rich-3c.sh` e `dist-sha256-3c.txt`;
  - 3b: patch `bd4668c1…eb19f`, tarball `d4172389…ed9a`. Guardada no M2 como `*-3b.*`.
- `/api/server/version`: `autonomia.patch = 'c2y-rich-5'`. Os demais campos continuam iguais (inclusive `view_once_notice: true`, que diz que o motor **sabe** criar o aviso; quem decide se cria é a configuração de cada caixa).

## c2y-rich-5 (16/10/2026)

### C1. Aviso de visualização única só na caixa que pediu

- Opção nova no config do app `chatwoot` do WAHA: **`c2yViewOnceNotice`** (boolean, **padrão desligado**). Está no `ChatWootAppConfig` (`dto/config.dto.ts`), com `@IsOptional() @IsBoolean()`. Sem ela no DTO, o `WAHAValidationPipe` (`whitelist: true`) apagaria a chave no `PUT`.
- **Desligada** (chave ausente, `false`, ou qualquer valor que não seja exatamente `true`): o mesmo que o WAHA da base. O motor faz o `logger.error` de sempre para o `UndecryptableMessage`, e nada chega ao Chatwoot: nenhum contato, conversa, mensagem ou mapeamento. Todas as caixas de hoje ficam assim até alguém ligar.
- **Ligada**: o aviso da c2y-rich-4, sem mudança (mensagem do cliente, `waha_view_once_unavailable`, deduplicação e `waha_view_once_resolved`).
- Onde fica a trava: no começo do consumidor `WAHAViewOnceUnavailableConsumer.Process`, antes de montar qualquer serviço do Chatwoot (`ViewOnceNoticeEnabled(container.ChatWootConfig())`). O valor é lido do app gravado no banco a cada job. Por isso ligar ou desligar vale para o próximo aviso, sem depender da escuta montada no início da sessão. O evento interno continua indo para a fila; com a opção desligada, o job termina sem fazer nada (só um `debug`).
- O `waha_view_once_resolved` (mídia que chega depois do aviso) não muda. Sem aviso gravado, a chave não aparece.

**Ligar nas caixas piloto (API de apps do WAHA, só com OK do Rodrigo).** A chave é a do motor (`X-Api-Key`, a mesma do `WAHA_API_KEY`), e nunca vai para o terminal nem para log.

1. Ache o id do app da caixa: `GET /api/apps?session=<sessão>`. A resposta traz o `config` inteiro, **inclusive o `accountToken`** do Chatwoot. Não imprima: grave num arquivo temporário só no host e apague depois.
2. Mande o app inteiro de volta com a chave nova: `PUT /api/apps/<id do app>`. O `PUT` **substitui** o app (`AppRepository.update`), então o corpo precisa ser o mesmo que o `GET` devolveu, só com a chave nova:

   ```json
   {
     "id": "<id do app>",
     "session": "<sessão>",
     "app": "chatwoot",
     "enabled": true,
     "config": { "...": "todos os campos que o GET devolveu, sem mudar nenhum", "c2yViewOnceNotice": true }
   }
   ```

3. Efeitos do `PUT`, já na base: o app do Chatwoot tem `restartOnChange: true`, então **a sessão reinicia** (o WhatsApp da caixa cai por alguns segundos), e o WAHA manda a nota "app atualizado" na conversa de comandos da caixa (`sendUpdatedMessage`). Faça fora do horário de pico.
4. Confira com `GET /api/apps/<id>`: `config.c2yViewOnceNotice` precisa vir `true`. Para desligar, o mesmo `PUT` com `false` (ou sem a chave).

**O que o chat2you faz com o aviso** (`Waha::RichNative::Inbound::ViewOnceUnavailable`, branch 1709):
- com a flag `whatsapp_rich_native` na conta: vira mensagem **do cliente**, visível, com o texto "abra no celular" (`waha.view_once_unavailable`, no idioma da conta). A IA não lê nem responde o aviso (`AgentTurnGuard`). Se a mídia chegar depois (`waha_view_once_resolved`), o aviso sai;
- sem a flag: atividade escondida, como se não existisse, que é o que a main vê.

Por isso a ordem é: flag `whatsapp_rich_native` ligada na conta **e** `c2yViewOnceNotice: true` na caixa. Só a caixa não basta para o atendente ver o aviso. Só a flag não cria nada.

### C2. Reação e edição na conversa da mensagem alvo

- `MessageReactionHandler` e `MessageEditedHandler` passam a postar na conversa da mensagem reagida ou editada: `ConversationById(conversation_id do mapeamento do alvo)`, como já fazem voto (`poll.vote.ts`), resposta a evento (`event.response.ts`) e apagar (`message.revoked.ts`). Assim não nasce conversa nova vazia quando o alvo está numa conversa antiga (resolvida).
- Sem o alvo no mapeamento (ou mapeamento sem `conversation_id`): a conversa do contato, como antes (`ConversationByContact`).
- Como: um gancho na `MessageBaseHandler` (`c2yInTargetConversation`, `false` por padrão). Só reação e edição ligam o gancho; os outros handlers não mudam. A busca do alvo é a mesma do `in_reply_to` (`findReplyToMapping`, que o `getReplyToChatWootMessageID` também usa).
- **`content_attributes.waha_edit.timestamp`**: a hora da edição no WhatsApp, em **epoch segundos** (número inteiro). Vem do próprio evento de edição (`payload.timestamp` do `message.edited`; no GOWS é o `Info.Timestamp` da mensagem de protocolo que traz a edição, via `parseTimestampToSeconds`), não da mensagem original. É o mesmo critério do `timestamp` do voto. Valor em milissegundos vira segundos (`EnsureSeconds`). Ausente, zero, negativo ou que não é número: **a chave não vai** (`EditTimestampSeconds`). O chat2you aplica a edição só se esse timestamp for igual ou mais novo que o `edited_at` guardado.
- Formato agora: `waha_edit = {text, edited_wa_id, from_me, timestamp?}`.

### Camadas da imagem (achado desta rodada)

O README da c2y-rich-3 já avisava: "O limite do overlay2 é 128 … um pacote futuro com mais de 4 JS novos precisa juntar os COPY". O script continuou com um `COPY` por arquivo, e as imagens passaram do limite sem ninguém notar:

| Imagem | Camadas |
|---|---|
| 2b | 96 |
| 3 / 3b | 120 |
| 3c | 128 |
| 4 | **130** |
| 5 | **29** (base 28 + 1) |

O daemon do M2 (colima, containerd/overlayfs) aceitou as 130, mas não é o store de produção. O moby recusa imagem acima de 125 camadas (`maxLayerDepth`, erro "max depth exceeded"). **Isso não foi testado aqui com o store clássico**, mas é motivo bastante para não levar a 3c nem a 4 a lugar nenhum. A 2b (96) continua dentro do limite.

Correção na raiz: o passo 3 do script agora faz **um `COPY dist/ /app/dist/`** do diretório preparado, que tem só os arquivos da tabela e os `.map` deles. O `COPY` de diretório acrescenta e troca arquivos em `/app/dist` e não apaga nenhum. Antes do build, o script confere que o diretório tem exatamente os arquivos esperados (106 = 52 JS + 52 `.map` + 2 YAML). Depois do build, confere que a imagem tem **base + 1** camadas, e falha se não tiver.

### Arquivos que mudam na c2y-rich-5

Fonte: `dto/config.dto.ts`, `consumers/waha/view_once.unavailable.ts`, `consumers/waha/base.ts`, `consumers/waha/message.reaction.ts`, `consumers/waha/message.edited.ts` (antes sem patch; agora exporta o handler), `messages/to/chatwoot/MessageEdited.ts`, `version.ts`, `structures/environment.dto.ts` e o teste novo `consumers/waha/c2y5.test.ts`.

Dist: 54 arquivos (eram 52). Entram `apps/chatwoot/dto/config.dto.js` e `apps/chatwoot/consumers/waha/message.edited.js`, com os hashes de "antes" lidos do build da tag limpa e conferidos na base de produção pelo passo 1 do script. Mudam também `base.js`, `message.reaction.js`, `MessageEdited.js`, `view_once.unavailable.js`, `version.js` e `environment.dto.js`. Os outros 46 têm o mesmo hash da c2y-rich-4. O dist inteiro comparado com `dist-base` dá exatamente esses 54 (38 alterados e 16 novos), sem nenhum arquivo removido.

### Validação c2y-rich-5 (M2)

- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 9 arquivos tocados: 0 avisos, 0 erros.
- Teste novo `c2y5.test.ts`: **24 de 24**, 0 falhas. Cobre:
  - a opção desligada (ausente, `false`, `"true"` em texto, `1`): o consumidor não monta serviço do Chatwoot e não chama contato, conversa, mapeamento nem envio;
  - a opção ligada: um aviso do cliente, mapeado no id `-C2YVO`;
  - desligar e ligar sem reiniciar (lido a cada job);
  - o DTO mantém a chave com `whitelist` e recusa valor que não é boolean;
  - reação e edição com alvo mapeado numa conversa antiga (`ConversationById(42)`, sem `ConversationByContact`), sem alvo (conversa do contato) e com mapeamento sem `conversation_id`;
  - um handler comum continua na conversa do contato, mesmo com `in_reply_to` mapeado;
  - `waha_edit.timestamp` em segundos, ms convertido, e ausente/nulo/zero/negativo/texto/NaN sem a chave. O corpo que vai ao Chatwoot leva a chave.
- Mutação: **9 de 9** quebras derrubaram testes (`mutation-r8.log` no M2). As quebras foram:
  - trava do consumidor removida (5 falhas) e trava aceitando qualquer valor verdadeiro (2);
  - reação fora da conversa do alvo (1) e edição fora da conversa do alvo (1);
  - sem a guarda do `conversation_id` (2) e todo handler na conversa do alvo (1);
  - timestamp nunca enviado (2), ms sem conversão (1), e zero/negativo aceitos (3).

  Os arquivos foram restaurados e conferidos por sha256.
- Suíte unit completa: **51 suítes, 712 testes. Falham 10**, os mesmos 10 da tag limpa (PixMessage, message.ack.utils, PhoneNumbersCacheRepository e session.abc; `diff` dos nomes contra `jest-base-failed.txt` vazio).
- Baileys real sobre o dist: `r9-real-baileys.js` (o r8 com o handshake `c2y-rich-5`) deu 37 de 37, `r6-viewonce` 4 de 4 e `listreply` 8 de 8.
- **Smoke de execução, pela primeira vez** (`smoke-r8.sh` no M2). O colima do M2 roda linux/amd64 emulado (`uname -m` = `x86_64` dentro do container). Rodou `--network none`, sem volume, com uma chave descartável:
  - respondeu em 23 s;
  - `/api/server/version` = `2026.9.2`, `GOWS`, `PLUS`, com o bloco `autonomia` da c2y-rich-5 completo;
  - `/ping` 200, `/health` `{"status":"ok"}` 200, e sem chave 401;
  - a chave e o header não aparecem no log;
  - o container foi removido no fim.

  O script de build continua pulando o próprio smoke quando o daemon não é x86_64. O smoke emulado foi rodado à parte, com as mesmas condições de isolamento.

**Imagem c2y-rich-5** (`autonomia-waha-c2y-rich:2026.9.2-c2y-rich-5`, linux/amd64, sobre `devlikeapro/waha-plus@sha256:ac5d6c131155df16e4a29c29efdbdf977788a0a4908dbe9d8edf4366202e9598`, ID local da base `sha256:7179f432…aff4`):
- passo 1: os 38 originais batem com "antes" na base e os 16 novos não existem nela;
- **29 camadas** (base 28 + 1 de overlay);
- ID local (índice OCI): `sha256:c20168aa74d56695bc7afca6c838693d0c4acc2a0e4f99c79aaad3a5df40d4a9`;
- manifest amd64: `sha256:e3b3b8ea1b013324d35656b154d2c827f945c3a478bf94485007ff35af4a78cd`;
- config (o image ID depois de um `docker load` com o store clássico): `sha256:3e3c081dfc459476b01da56153e2c3490a47cbb2d5203827f4dabbc85b1cafbd`;
- LABELs `autonomia.patch=c2y-rich-5` e `autonomia.patch-sha256=228ee41a…b011`;
- 54 arquivos de runtime conferidos dentro da imagem pelo script (`docker create` + `docker cp`), iguais ao `dist-sha256.txt`;
- tarball `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-5.tar`: **2269783552 bytes**, sha256 `e4e5ed3c9bfa5a1873766f115a0685708e4ec8e44d8a67ffdb69ce19ed77b0c7` (conferido de novo com `shasum` à parte; mesmo valor em `autonomia-waha-c2y-rich_2026.9.2-c2y-rich-5.tar.sha256`).

**Chamada:**

```sh
WAHA_C2Y_BASE=sha256:7179f432b837e5f902f49005ec5ca762bf5fbc09cf2b8538af95a077e6d5aff4 \
WAHA_C2Y_BASE_SOURCE=devlikeapro/waha-plus@sha256:ac5d6c131155df16e4a29c29efdbdf977788a0a4908dbe9d8edf4366202e9598 \
WAHA_C2Y_DIST_DIR=…/waha/dist WAHA_C2Y_OUT_DIR=…/out WAHA_C2Y_SKIP_SMOKE=1 \
./build-waha-c2y-rich.sh autonomia-waha-c2y-rich:2026.9.2-c2y-rich-5
```

**Não validado na c2y-rich-5:** o mesmo da 3c e da 3d (abaixo). Também:
- o `PUT /api/apps/<id>` de verdade com a chave nova. O DTO foi testado com `class-validator`, não por HTTP;
- reação e edição de verdade numa conversa antiga resolvida. Não foi visto se o Chatwoot reabre a conversa ao receber a mensagem; é o mesmo caminho que voto e resposta a evento já usam;
- o formato real do `timestamp` do `message.edited` no GOWS. Foi lido do código (`toWAMessage` → `parseTimestampToSeconds(Info.Timestamp)`), não visto em evento real;
- o `docker load` da imagem num host com o store clássico. As 29 camadas ficam longe do limite.

## Revisão 3d: ressalvas da revisão da 3c (16/10/2026)

1. **Versão.** `version.ts` passa a `patch: 'c2y-rich-4'`. O exemplo e a descrição do Swagger (`environment.dto.ts`) foram atualizados com todos os campos atuais. O script e a label `autonomia.patch` também mudaram para `c2y-rich-4`, e a imagem tem a tag `…:2026.9.2-c2y-rich-4`.
2. **`waha_view_once_resolved` decidido pelo protobuf.** Antes, o campo dependia de `waha_media.view_once`. Agora o `MessageBaseHandler` pergunta `c2yIsViewOnce(payload)`, e o `message.any` responde com o `IsViewOnce` do protobuf: o invólucro `viewOnceMessage*`, os flags `IsViewOnce*` do whatsmeow ou o `viewOnce` da mídia. Com isso, a mídia de visualização única **sem** download (falha, mimetype filtrado ou formato do GOWS só com flag) também resolve o aviso. Os outros handlers respondem `false`. A pergunta fica dentro do try/catch.
3. **Job sem o evento bruto.** O payload do evento interno leva só `Info {Chat, ID, IsFromMe:false, IsGroup:false, Timestamp}`, `IsUnavailable` e `UnavailableType`. Nada de `PushName`, `Sender`, `SenderAlt` nem `DecryptFailMode`. Sem `SenderAlt`, um chat @lid acha o telefone por `findPNByLid`, como o conector já faz quando o motor não manda (`LidContactInfo`).
4. **Ações do atendente sobre o aviso.** O id do aviso (`<ID>-C2YVO`) não existe no WhatsApp. Por isso:
   - responder citando o aviso: o texto sai **sem** a citação;
   - reagir, editar ou apagar o aviso: a ação é ignorada e nada vai ao WhatsApp. A reação e a edição devolvem `null` sem nota de erro;
   - em todos esses casos sai um log curto só com `chatwoot_message_id`, sem telefone.

   Guardas em `message_created.getReplyTo`, `C2yReactionHandler`, `C2yEditHandler` e `MessageDeletedHandler`, que agora é exportado para teste. A detecção fica em `IsViewOnceNoticeId` e `HasViewOnceNotice`, no `ViewOnceNotice.ts`.
5. **Risco conhecido: reenvio com o chat em PN em vez de LID.** O aviso usa o chat do `UndecryptableMessage` (`Info.Chat`). Se o celular reenviar o conteúdo e o reenvio vier com o chat em outro formato (PN, `…@s.whatsapp.net`, em vez de `…@lid`, ou o contrário):
   - a deduplicação e o `resolved` **continuam funcionando**, porque `getChatWootMessage` busca só por `app_pk` + `message_id` e ignora o `chat_id` (ver o item 4 da 3b);
   - mas a mídia pode cair em **outra conversa** do Chatwoot, se o contato PN e o contato LID não estiverem unificados. Nesse caso o `waha_view_once_resolved.notice_message_id` aponta para uma mensagem de outra conversa, e o chat2you precisa trocar o aviso pelo id, não pela posição na conversa. Não foi visto em aparelho. É o mesmo comportamento de qualquer mensagem que chega ora como PN, ora como LID.

   O consumidor do lado do chat2you já existe (commit `5c3d77c222`, branch 1709, `Waha::RichNative::Inbound`); a revisão leu uma versão anterior.

**Validação 3d (M2):**
- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 12 arquivos tocados: 0;
- testes novos e atualizados:
  - payload sem o evento bruto (o JSON do job não tem nome, `Sender`, `SenderAlt` nem `DecryptFailMode`);
  - `resolved` com download que falhou, `resolved` no formato GOWS só com flag;
  - 7 casos de `IsViewOnceNoticeId` e o `HasViewOnceNotice`;
  - resposta citando o aviso sai sem citação, e citando mensagem real mantém a citação;
  - reação, edição e exclusão do aviso ignoradas, e exclusão de mensagem real continua indo ao WhatsApp.
  - As suítes ligadas (motor, aviso, ações, `message_created`) deram 136 de 136;
- mutação: 9 de 9 quebras derrubaram testes. As quebras foram: `resolved` sem a guarda, `message.any` nunca visualização única, `message.any` só pelo flag da mídia, payload com o evento bruto, guarda de resposta desligada, de reação, de edição, de exclusão, e `IsViewOnceNoticeId` com `includes`;
- suíte unit completa: 50 suítes, 688 testes. Falham 10, os mesmos 10 da tag limpa (nomes conferidos);
- Baileys real sobre o dist: `r8-real-baileys.js` (handshake `c2y-rich-4`) deu 37 de 37, `r6-viewonce` 4 de 4 e `listreply` 8 de 8;
- o passo 1 do script também conferiu o `message_deleted.js` original na base de produção, e bateu.

**Imagem 3d** (`autonomia-waha-c2y-rich:2026.9.2-c2y-rich-4`, linux/amd64, mesma base e mesmo processo; o smoke de execução não rodou porque o daemon é aarch64):
- ID local (índice OCI): `sha256:49b8c1f0da9a428d6a0a9739531dc8297e81da3a71d033dedc0c852ae236b431`;
- manifest amd64: `sha256:33e6d9f11d3dd8b5bd58e58f06da6592d672bbbdcacca06b5c257dab3e660172`;
- config (o image ID depois de um `docker load` com o store clássico): `sha256:1910b0cbc744132681dc2460415cda5e5b16d4173c73d9bdcbd77209a7e6117d`;
- 52 arquivos de runtime conferidos dentro da imagem, iguais ao `dist-sha256.txt`;
- tarball `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-4.tar`: 2269974016 bytes, sha256 `bc115ade475d265d8a15e237621a782275f94415626fed8b26a3e45e5be6e8ac`.

**Não validado na 3d:** o mesmo da 3c (abaixo), mais o risco do item 5.

## Revisão 3c: aviso de visualização única (aprovado pelo Rodrigo, 16/10/2026)

**O que faz.** Quando um contato manda visualização única numa conversa individual, o WhatsApp não entrega a mídia ao aparelho vinculado (investigação abaixo). O motor passa a avisar o conector, e o conector cria no Chatwoot uma mensagem **do cliente** (incoming, não privada):
- `content`: "Você recebeu uma mensagem de visualização única. Por motivos de privacidade, você só pode abrir essa mensagem no seu celular." É a chave i18n `whatsapp.to.chatwoot.message.view_once.unavailable`, em pt-BR e en-US, como o WhatsApp Web mostra;
- `content_attributes.waha_view_once_unavailable = {from_me: false, id: "false_<chat>_<ID>"}`, onde `id` é o id serializado real da mensagem no WhatsApp.

**Motor** (`session.gows.core.ts`, `subscribeEngineEvents2`):
- o `events.UndecryptableMessage` vira o evento **interno** `c2y.message.view_once.unavailable`, quando todas estas condições valem: `IsUnavailable === true`, `UnavailableType === "view_once"`, não é `IsFromMe`, não é `IsGroup`, o chat não é grupo, broadcast nem newsletter, e há `ID` e `Chat`. A guarda e o payload ficam em `core/engines/gows/c2y.viewonce.ts`;
- o payload tem o mesmo id e o mesmo formato de chat de uma mensagem recebida do GOWS, então o conector acha o mesmo contato e a mesma conversa;
- esse evento **não** é um valor de `WAHAEvents`, então nenhum webhook o recebe, nem com `*` (há teste para isso);
- o `logger.error` original da linha ~509 continua como estava. Só o GOWS emite esse evento.

**Conector:**
- tem fila nova, `chatwoot.waha | c2y.view_once.unavailable`, registrada em `app.module`, `QueueRegistry`, `QueueManager` e `ChatWootWAHAQueueService`;
- o consumidor `consumers/waha/view_once.unavailable.ts` usa o `MessageBaseHandler`, o mesmo caminho de toda mensagem recebida, e trava pela mesma chave de chat do `message.any`.

**Deduplicação e troca pela mídia** (`messages/to/chatwoot/ViewOnceNotice.ts`):
- o aviso é mapeado com um id próprio, `<ID>-C2YVO`, como o upstream já faz com as chamadas (`BuildFakeCallMessageId`). Ids do WhatsApp são alfanuméricos, então o `-` impede colisão;
- o whatsmeow pode emitir o mesmo id de novo depois do pedido de reenvio. Nesse caso o conector acha o aviso já mapeado e não cria outro;
- se a mensagem real já estiver no Chatwoot (o conteúdo chegou antes), o conector não cria aviso;
- se o conteúdo chegar **depois** do aviso, o caminho normal baixa a mídia com `waha_media.view_once = true` (prova abaixo). O conector então soma `content_attributes.waha_view_once_resolved = {id, notice_message_id}`, e o chat2you troca o aviso pela mídia. A mídia não é descartada como duplicata, porque o aviso não ocupa o id real;
- a busca do aviso fica dentro de um try/catch. Se falhar, sai um `warn` curto com a classe do erro e a mídia segue sem a chave.

**Contrato para o chat2you.** `waha_view_once_unavailable` mostra o aviso. `waha_view_once_resolved.notice_message_id` aponta para a mensagem do aviso, que deve ser trocada ou escondida. Para saber se o motor tem o recurso, use `autonomia.view_once_notice === true`.

**Validação 3c (M2):**
- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 14 arquivos tocados: 0;
- testes novos: 29 de 29. São `c2y.viewonce.test.ts` (20: guarda, payload, lid, timestamp e evento fora de `WAHAEvents`) e `view_once.c2y4.test.ts` (9: aviso do cliente com o texto pt-BR, mapeamento só no id do aviso, mesmo id duas vezes gera um aviso, mensagem real já existente não gera aviso, texto en-US, payload, e na mídia depois do aviso: `resolved` presente, ausente sem aviso, ausente sem visualização única, e falha de busca sem quebrar e sem telefone no log);
- mutação: 9 de 9 quebras derrubaram testes. As quebras foram: sem `fromMe`, sem `IsGroup`, sem grupo pelo jid, qualquer `UnavailableType`, falha de decriptação comum, deduplicação ignorando a mensagem real, deduplicação ignorando o aviso, `resolved` sem a guarda de visualização única, e `resolved` relançando o erro;
- suíte unit completa: 49 suítes, 671 testes. Falham 10, os mesmos 10 da tag limpa (nomes conferidos);
- Baileys real sobre o dist: `r7-real-baileys.js` (o r5 com o handshake novo) deu 37 de 37, `r6-viewonce-real-baileys.js` 4 de 4 e `listreply-real-baileys.js` 8 de 8. O `r5` e o `r2` falham só no handshake exato, que agora tem `view_once_notice`. O `r4` é de uma rodada anterior e também falha em `defaults` e `order`, que a rodada 5 mudou de propósito;
- o passo 1 do script também conferiu o `core/engines/gows/session.gows.core.js` original na base de produção (`3306556b…`), e bateu.

**Imagem 3c** (`autonomia-waha-c2y-rich:2026.9.2-c2y-rich-3c`, linux/amd64, mesma base e mesmo processo; o smoke de execução não rodou porque o daemon é aarch64):
- ID local (índice OCI): `sha256:9c6665aad0590f146c035196b64a1bbf7ad48fb67367c81c65bddd759a6ae499`;
- manifest amd64: `sha256:eac6f703849683947703e16650e9e4bd891011388118ab6adead59147d395a13`;
- config (o image ID depois de um `docker load` com o store clássico): `sha256:9c85c0081c1100709e5c0f2f2d1d615a0da503614e87af750111adc67eb74746`;
- 51 arquivos de runtime conferidos dentro da imagem com `docker create` + `docker cp`, iguais ao `dist-sha256.txt`;
- tarball `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-3c.tar`: 2269967872 bytes, sha256 `9ac5f91efb223d25ecb0a366c3ca023f6b4c50ed541d457c239ca34ee342448c`.

**Não validado na 3c:**
- um `UndecryptableMessage` real vindo do GOWS. Os nomes dos campos (`Info.Chat`, `IsUnavailable`, `UnavailableType`) foram lidos do struct do whatsmeow, que não tem tags json, e batem com o log existente, que já lê `data.Info.Chat`. O GOWS-plus é privado e não foi lido;
- o pipeline rxjs dentro da sessão (testei a guarda e o payload, não a sessão rodando);
- se o celular reenvia o conteúdo, e portanto o `resolved` de ponta a ponta;
- a fila nova com Redis e BullMQ de verdade, e o smoke `/api/server/version` (fica para o canário).

## Visualização única no motor: investigação (16/10/2026)

**Conclusão: o aparelho vinculado (o WAHA) não recebe a chave da mídia de visualização única.** Não há o que baixar. Por isso a 3c cria o aviso, e não um download.

**Protocolo.** Para dispositivo vinculado, o servidor do WhatsApp entrega a mensagem de visualização única sem nenhum `<enc>`. No lugar vem um nó `<unavailable type="view_once"/>`. Sem ciphertext não há `Message`, e portanto não há `mediaKey`, `directPath` nem `url`. As duas bibliotecas de protocolo modelam isso de propósito:
- **whatsmeow** (base do GOWS; clone `0b0a1cda`, de 16/10/2026):
  - `message.go:324-333`: com `unavailable` e sem `enc`, emite `events.UndecryptableMessage{IsUnavailable: true, UnavailableType: "view_once"}` e retorna;
  - `types/events/events.go:288-308`: o campo vem com o comentário *"Some message types are intentionally unavailable"* e com a constante `UnavailableTypeViewOnce = "view_once"`;
  - nesse caminho, o whatsmeow também pede a mensagem ao celular (`immediateRequestMessageFromPhone`, que faz um `PLACEHOLDER_MESSAGE_RESEND`). Se o celular respondesse com o conteúdo, ele chegaria como um `events.Message` normal.
- **Baileys** (NOWEB), em `lib/Utils/decode-wa-message.js:223-225` e `311`: o mesmo nó vira `key.isViewOnce = true`, sem conteúdo. O comentário em `session.noweb.core.ts:3220` diz o mesmo: *"View-once messages arrive with key.isViewOnce=true but no message content"*.

**O WAHA hoje.**
- `session.gows.core.ts:509-513`: o `events.UndecryptableMessage` só gera um `logger.error`, com chat e remetente. A mensagem não vira evento `message`/`message.any` e não chega ao Chatwoot.
- Não existe hoje nenhum caminho do GOWS para o Chatwoot quando a mensagem é de visualização única que não veio. A bolha "abra no celular" não está nesta imagem: procurei nos i18n e no conector e não achei. Portanto ela nunca dispara a partir do GOWS. O evento interno `c2y.message.unavailable` (citado na rodada 2) também não existe.

**Se a chave chegar** (mensagem antiga, cliente antigo, ou uma resposta do celular ao pedido de reenvio), o WAHA já baixa a mídia como comum e manda `waha_media.view_once = true`, sem precisar de patch:
- o `shouldProcessIncomingMessage` deixa passar, porque o `normalizeMessageContent` desembrulha `viewOnce*`;
- o `extractMediaContent` acha a mídia, e o `GOWSEngineMediaProcessor` baixa pelo `DownloadMedia`.

Prova sobre o dist da 3b, com o Baileys real: `validate/r6-viewonce-real-baileys.js`, 4 de 4 (`viewOnceMessage`, `V2`, `V2Extension` com PTT, e o formato já desembrulhado com `IsViewOnce`).

**Decisão do Rodrigo (16/10).** Criar o aviso como o WhatsApp Web mostra. Está implementado na 3c, acima.

**Não validado.**
- Comportamento em aparelho real: se o celular responde ao pedido de reenvio com o conteúdo de visualização única. A expectativa, pela regra do WhatsApp de que a visualização única só abre no celular, é que não responda.
- O código do GOWS-plus `v1.0.48` (repositório privado) não foi lido. A leitura foi do whatsmeow público.

## Revisão 3b: achados da revisão do conector

1. **Resposta a evento criado no celular da empresa** (médio). Antes, o `isOurEvent` aceitava qualquer evento do nosso número, e o evento criado no app do celular também é espelhado e mapeado. Correção: além do número, o evento precisa ter sido enviado pelo conector. A marca é o `parts` do mapeamento: o `message_created` grava `parts` (≥ 1) em toda mensagem que o conector envia, e o espelhado do celular fica com `parts` nulo (`migrations/002_message_status.ts`, `ChatwootMessage.parts`: "null - mirrored from WhatsApp"). O `sendEvent` não aceita id (GOWS `sendEvent`, `MessageRequest` sem `id`), então não dá para usar um id determinístico como na enquete sem mexer no motor. Função nova: `SentByConnector`. O lado do chat2you (esconder a resposta a evento não nativo) fica com o chat2you.
2. **Falha de download com `media` nulo** (baixo). Agora só conta como falha quando o motor diz que falhou (`media.error`). Evidência no código: em `MediaManager.processMedia`, download desligado ou mimetype filtrado devolvem `{url:null, filename, mimetype}` **sem** erro, e o erro de download vira `media.error`. `media` nulo só aparece quando o processador nem rodou (`downloadMediaSafe` lançou, ou outro motor). Nesse caso fica a nota da main, sem `waha_media_failed` e sem nova tentativa (antes eram 2 chamadas `getMessageById` por mídia).
3. **Aviso de temporária oscilando** (médio, plausível). `ephemeral_expiration` passa a ser `null` quando a mensagem não informa: sem `contextInfo` (texto puro `conversation`), `contextInfo` sem `expiration`, ou `0` com `_data.IsEphemeral === true`. Só sai `0` quando vem `0` explícito. O `events.Message` do whatsmeow tem `IsEphemeral`, mas não tem os segundos, por isso ele só serve para descartar um `0` contraditório. O chat2you já ignora valor que não é Integer (`inbound/context.rb`), então `null` não muda o estado da conversa. Limite: se o motor nunca mandar `expiration: 0` explícito, o aviso "desativadas" não aparece. Fica para o teste em aparelho.
4. **Busca do evento com `from` em @lid** (médio, plausível): **recusado com evidência**. `MessageMappingService.getChatWootMessage` chama `WhatsAppMessageRepository.getByMessageId`, que filtra só por `app_pk` e `message_id`. O `chat_id` passado não entra na busca, então um cliente em @lid acha o evento mapeado com o jid do telefone. Ficaram um comentário no código e um teste com `from` em @lid.
5. **`from_me` ausente em `waha_media_failed` e `waha_order`** (alto). As duas chaves agora levam **sempre** `from_me` boolean (`payload.fromMe === true`). Sem `fromMe` no payload, vai `false`. Contrato com o chat2you: `media_failed` e `order` só transformam com `from_me == false`. Ausente = fica a main. Pulam também `outgoing? && !private`. **Atenção ao chat2you:** a nota privada que o conector cria sai sempre OUTGOING (`base.ts`: "Private notes can only be sent as outgoing messages"), **inclusive a do cliente**. A paridade mostra `failed_no_caption` e `order` como `outgoing/private` com `fromMe:false`. Por isso `message.incoming?` não serve de guarda.

## Validação da 3b (M2, 16/10/2026)

- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 6 arquivos tocados: 0 avisos, 0 erros.
- Suíte unit completa: 47 suítes e 639 testes. Falham 10 testes em 4 suítes (PixMessage, message.ack.utils, PhoneNumbersCacheRepository e session.abc), os mesmos 10 da tag limpa. As 4 suítes do pacote rodaram depois do teste de presença de `from_me`: 164 de 164.
- Testes novos: download desligado, mimetype filtrado, `media` nulo e ausente não são falha e não pedem nova tentativa; `from_me` em `waha_media_failed` e `waha_order` com cliente, celular da empresa e `fromMe` ausente, sempre boolean, nos três caminhos (com legenda, sem legenda e pedido); `ephemeral_expiration` nulo sem `contextInfo` ou sem `expiration`, `0` explícito, `0` com `IsEphemeral`, e um chat de 24 h alternando texto com e sem `contextInfo` sem nunca dar `0`; evento espelhado do celular (`parts` nulo ou ausente) ignorado sem criar nem mapear nada; resposta com `from` em @lid achada pelo id.
- Mutação: 8 guardas quebradas, uma de cada vez, e todas derrubaram testes.
  - A checagem de origem do evento (2 falhas), `media` nulo tratado como falha (4), sem `expiration` virando `0` (5), `IsEphemeral` ignorado (1), `from_me` fixo em `false` na mídia (3) e no pedido (2).
  - Tirar o `from_me` das duas chaves derruba a suíte já na compilação de tipos (TS2741).
  - Os arquivos foram restaurados e conferidos por sha256.
- Com o Baileys real, sobre o `dist`: `validate/r5-real-baileys.js` passa 37 de 37 (com os nomes do Go para `ContextInfo`, `Expiration` e `OrderMessage`) e `listreply-real-baileys.js` passa 8 de 8.
- Paridade com a main: `r4-parity-run.js` sobre `dist-base` e sobre o `dist`, mais `r4-parity-compare.js`, dá 23 de 23. A fixture `failed_no_caption` (`media` nulo) agora sai sem `waha_media_failed`, que é o esperado pelo achado 2.
- Dist: mudam 3 dos 47 arquivos (`c2y3.js`, `event.response.js`, `UnsupportedMessage.js`). O dist inteiro comparado com `dist-base` dá exatamente os mesmos 47 (34 alterados e 13 novos), sem nenhum arquivo removido.

## Imagem construída (M2, 16/10/2026, c2y-rich-3b)

- Chamada: igual à da c2y-rich-3 (abaixo), com a tag `autonomia-waha-c2y-rich:2026.9.2-c2y-rich-3b`.
- Imagem linux/amd64 com 120 camadas, como a 3 (nenhum arquivo novo).
  - ID local (índice OCI): `sha256:900c80be6454f5e5f5b850b5bc43086a690e72487e681118ed93c41067b75a4e`;
  - manifest amd64: `sha256:79d2561675d64c22b8ca5b2280b2af44711648162482add0e041ea526f48d165`;
  - config: `sha256:6f7a748272786500d69d9105cd84e1cc6f920e67ef069930fb6fbb90c57567a0`;
  - LABELs `autonomia.patch=c2y-rich-3` e `autonomia.patch-sha256=bd4668c1…eb19f`.
- O script conferiu os 47 arquivos dentro da imagem.
- Tarball: `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-3b.tar`, 2269913600 bytes, sha256 `d4172389f5e04df4ec65b40f7a114dce04eed7d110161d9ebfdfbc69358eed9a`.
- Rollback: para a 2b ou para a base de produção, como na seção ROLLBACK. A imagem e o tarball da c2y-rich-3 continuam no M2, mas não devem ser usados.
- Não validado: o smoke amd64 (o daemon do M2 é aarch64) e nada em aparelho. Em especial, ainda falta ver em aparelho se o GOWS manda `expiration: 0` explícito ao desligar a temporária, e a resposta a um evento criado no celular (deve ser ignorada).

---

## Histórico: c2y-rich-3 (antes da revisão 3b)

Este pacote é só código e build local. Não houve deploy, push nem contato com os motores de produção.

- Base do patch: WAHA tag `2026.9.2` = commit `90ba445a0e765701c8910f0fac08176250c3e0fd`.
- Patch: `waha-2026.9.2-c2y-rich.patch`, sha256 `980e37b8e08bf5865f7f3365cf6d91be4a2fc79b8a375697fc7a21c6d246a9d2` (63 arquivos). Contém o c2y-rich-2b inteiro mais a rodada 2.
  - Passa em `git apply --check` sobre a tag limpa (`git archive 90ba445a`).
  - Aplicado sobre a tag limpa e compilado (`yarn build`), reproduz os 47 hashes do `dist-sha256.txt` (47 de 47).
- Patch anterior (c2y-rich-2b, sha256 `ec2861d6…b52c`): guardado no M2 como `waha-2026.9.2-c2y-rich-2b.patch`, com o script `build-waha-c2y-rich-2b.sh` e a tabela `dist-sha256-2b.txt`, para rollback de código.
- `/api/server/version` passa a dizer `autonomia = {patch:'c2y-rich-3', rich_native:['options','location','contact','poll','link_button','event'], list_reply:true, poll_vote:true, reactions:true, edit:true, media_as_media:true, format:'c2y-1', event_response:true}`.

## Rodada 2 (c2y-rich-3): o que o conector faz

A regra continua a mesma: na entrada, o conector cria **a mesma mensagem da main** (mesmo `content`, `message_type`, `private`, anexos e `in_reply_to`) e só acrescenta chaves `waha_*` em `content_attributes`. Quem muda a apresentação é o chat2you, com a flag `whatsapp_rich_native`. A prova está em `validate/r4-parity-*.js`: 23 cenários passam pelo `dist` limpo da tag e pelo `dist` com o patch, e o resultado é idêntico depois de tirar as chaves `waha_*`.

Chaves novas (conector → chat2you):

| Chave | Quando | Formato |
|---|---|---|
| `waha_media` | mensagem com anexo baixado (`TextMessage`) | `{kind: voice\|audio\|image\|video\|document\|sticker, mimetype, filename\|null, ptt, view_once, animated, lottie}` |
| `waha_album` | cabeçalho de álbum (`AlbumMessage`) | `{expected_images, expected_videos}` |
| `waha_location` | localização e localização ao vivo | `{latitude:Number, longitude:Number, name, address, url, live, caption}`; não sai se as coordenadas não forem números |
| `waha_contacts` | contato(s) compartilhado(s) | `[{full_name, phones:[...], wa_id}]`, na ordem dos `.vcf`; não sai se algum vCard falhar |
| `waha_quote` | mensagem que cita outra (`payload.replyTo`) | `{wa_id, participant, from_me, body (≤280 caracteres), has_media, chatwoot_message_id}` |
| `waha_media_failed` | o download da mídia falhou | `{kind, mimetype, filename, caption, reason}`; `reason` = só a classe do erro |
| `waha_revoke` | nota "apagada no WhatsApp" | `{revoked_wa_id, from_me}` |
| `waha_context` | toda mensagem ao vivo do `message.any` | `{ephemeral_expiration (s, 0 = desligada), forwarded, forwarding_score}` |
| `waha_order` | pedido (`orderMessage`) na nota de não suportada | `{order_id, title, text, item_count, total_amount, currency, status, seller_jid}` |
| `waha_unknown.gif` | não suportada que é GIF | `true` (só aparece quando é) |
| `waha_event_response` | resposta a evento nosso (mensagem nova, INCOMING) | `{event_message_id, response: going\|not_going\|maybe, extra_guests, response_id, timestamp}` + `in_reply_to` |

E mais:
- **Áudio ouvido:** quando chega o ack `PLAYED` de mensagem nossa, o PATCH de status manda também `c2y_played_at` (ISO 8601). Sem o ack `PLAYED`, o corpo do PATCH é o da main (`{status}`).
- **Saída, botão de link:** `waha_native.kind = 'sendLinkCustomPreview'`, payload `{text, preview:{url, title, description, image?:{url, mimetype}}}`. Com imagem: `POST /api/send/link-custom-preview` (`linkPreviewHighQuality: true`, sem id: o endpoint não aceita). Sem imagem: `sendText` com `linkPreview: true` e o id determinístico (o GOWS dá 500 sem imagem). Texto sem a url, url que não é http(s), título ou descrição que não são texto: não envia e manda o texto uma vez (o controller do WAHA responde 500, não 4xx, nesses casos).
- **Saída, evento:** `waha_native.kind = 'sendEvent'`, payload `{event:{name, description?, startTime (s), endTime?, location?:{name}}}`. `POST /api/{sessão}/events`, sem id, `extraGuestsAllowed` sempre `false`. Nome vazio, hora que não é inteiro em segundos ou fim antes do início: não envia e manda o texto uma vez. Cancelar evento não existe no motor e não foi oferecido.
- **Entrada, resposta ao evento:** o conector ouve `event.response` (fila nova `chatwoot.waha | event.response`). `event.response.failed` não é ouvido.
- 4xx/501 nos dois envios novos: texto uma vez. 5xx ou timeout: `UnrecoverableError` sem texto, como as outras nativas.

## Desvios do contrato (e por quê)

1. **Nova tentativa de download desligada por padrão.** O contrato pede 2 tentativas (3 s e 10 s). Ela muda o resultado da main para quem não tem a flag (mídia em vez do aviso), e a decisão (b) é do Rodrigo. Ficou atrás de `WAHA_C2Y_MEDIA_RETRY=true` no motor. Além disso, as esperas viraram **2 s e 4 s**, com teto de 4 s por chamada (pior caso 14 s), porque o job segura o mutex do chat por no máximo 20 s (`JOB_LOCK_TTL`); com 3 s + 10 s + downloads o lock venceria e outra mensagem do mesmo chat entraria fora de ordem. A tentativa só acontece quando o motor **tentou e falhou** (`media.error`, ou `media` nulo); mídia não baixada de propósito (download desligado, mimetype filtrado) não é pedida de novo. Não roda na importação de histórico.
2. **`waha_context` sai em toda mensagem ao vivo**, mesmo com os valores padrão. O contrato dizia "quando algum valor não é padrão", mas o chat2you precisa do `0` para perceber que as mensagens temporárias foram desligadas. Não sai na importação de histórico (senão cada mensagem antiga mudaria o estado da conversa).
3. **`waha_quote.from_me`** só é calculado quando a citada **não** está mapeada (o único caso em que o chat2you usa o campo): compara o `participant` com o número e o lid da sessão (`GET /api/sessions/{sessão}`). Se não der para ler, fica `null` e o log leva só a classe do erro.
4. **Resposta de evento: perspectiva da chave.** O GOWS entrega a chave do evento como o **cliente** a escreveu (diferente do voto de enquete, que passa por `fixPollCreationKey`): o nosso evento chega como `{remoteJid: nosso número, fromMe: false}` e o evento do próprio cliente como `{remoteJid: nosso número, fromMe: true}`. Por isso o "só quando `eventCreationKey.fromMe`" do contrato daria o resultado ao contrário. O handler trata as duas perspectivas: chave apontando para o nosso número → nosso se `fromMe: false`; apontando para o cliente → nosso se `fromMe: true`; grupo → nosso se o `participant` da chave é o nosso número. Além disso, o evento precisa estar no mapeamento.
5. **Resposta de status (status reply) fica igual à main:** sem chaves `waha_*` e sem `waha_quote` (a citada é o status, e o conteúdo já é montado em volta dele).
6. **Item 11 (visualização única), parte do motor: NÃO implementada.** A ordem do contrato pede a verificação no canário antes de escrever o patch no `session.gows.core.ts`, e a decisão (f) é do Rodrigo. O que já existe: se a mídia de visualização única chegar, `waha_media.view_once = true` (pelos flags `IsViewOnce*` do whatsmeow, pelos invólucros `viewOnceMessage*` ou pelo campo `viewOnce` da mídia). O evento interno `c2y.message.unavailable` não existe nesta imagem.
7. **Normalização** (`normalizeMessageContent` do Baileys) também na detecção de localização e contato, como o item 8 pede. O whatsmeow já desembrulha `ephemeralMessage`/`viewOnce*`, então no GOWS isso não muda nada na prática; a prova de paridade confirma a mesma saída.

## Arquivos que mudam na rodada 2

Fonte (16 a mais, 63 no total): `c2y3.ts` e `c2y3.retry.ts` (novos, helpers puros), `consumers/waha/event.response.ts` (novo), `TextMessage.ts`, `LocationMessage.ts`, `ShareContactMessage.ts`, `AlbumMessage.ts`, `HasMediaWithNoMediaMessage.ts`, `UnsupportedMessage.ts`, `message.any.ts`, `base.ts`, `message.revoked.ts`, `message.ack.ts`, `MessageStatusService.ts`, `client/Conversation.ts`, `native.ts`, `message_created.ts`, `WAHASelf.ts`, a fila (`QueueName`, `QueueRegistry`, `QueueManager`, `ChatWootWAHAQueueService`, `app.module`), os 2 YAML, `version.ts`, `environment.dto.ts`, e 4 arquivos de teste novos.

Dist (47; eram 35): lista em `dist-sha256.txt`. Mudam 34 e surgem 13 (os 10 novos da 2b mais `c2y3.js`, `c2y3.retry.js` e `event.response.js`). Comparando o `dist` com o build da tag limpa (`dist-base`, sem `.map`, `.d.ts` e testes), mudam exatamente esses 47 e nenhum some.

## Validação da rodada 2 (M2, 16/10/2026)

- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 29 `.ts` tocados: 0 avisos, 0 erros.
- `prettier`: **não aplicado**. O do repositório é o 1.19.1, que não lê `import type` nem `satisfies` e reformatava linhas do upstream e da 2b; a formatação foi feita à mão no padrão do arquivo.
- Suíte unit completa (`jest --selectProjects unit`): 47 suítes, 620 testes; 10 falham em 4 suítes (PixMessage, message.ack.utils, PhoneNumbersCacheRepository, session.abc). São exatamente os mesmos 10 da tag limpa (`diff` dos nomes vazio).
- 142 testes novos em 4 suítes (`c2y3.test.ts`, `inbound.c2y3.test.ts`, `event.response.test.ts`, `message_created.c2y3.test.ts`), todos passando.
- Mutação: 11 guardas quebradas uma de cada vez (falha de download sem erro, flag da nova tentativa, perspectiva da chave do evento, texto sem url, imagem do link, status reply, saneamento do `reason`, `from_me` só sem mapeamento, contexto no histórico, `played_at` só no `PLAYED`, resposta do próprio número): todas derrubam pelo menos 1 teste. Os arquivos foram restaurados e conferidos por sha256.
- Com o Baileys real, sobre o `dist`: `validate/r4-real-baileys.js` 29 de 29 (chaves do GOWS em camelCase e em PascalCase, invólucros `ephemeral`/`viewOnce*`/`documentWithCaption`, figurinha Lottie, pedido com os nomes do Go, i18n, handshake). `listreply-real-baileys.js` continua 8 de 8.
- Paridade com a main: `validate/r4-parity-run.js` + `r4-parity-compare.js`, 23 de 23.
- Logs novos: só ids (mensagem do Chatwoot, id curto do WhatsApp, sessão) e classe do erro. Testes garantem que telefone, chave e texto não aparecem.

## Imagem construída (M2, 16/10/2026, c2y-rich-3)

- Base: a mesma de produção, `devlikeapro/waha-plus@sha256:ac5d6c13…9598` (ID local `sha256:7179f432…aff4`). O passo 1 passou: os 34 arquivos originais batem com "antes" e os 13 novos não existem nela.
- Chamada:

  ```sh
  WAHA_C2Y_BASE=sha256:7179f432b837e5f902f49005ec5ca762bf5fbc09cf2b8538af95a077e6d5aff4 \
  WAHA_C2Y_BASE_SOURCE=devlikeapro/waha-plus@sha256:ac5d6c131155df16e4a29c29efdbdf977788a0a4908dbe9d8edf4366202e9598 \
  WAHA_C2Y_DIST_DIR=…/waha/dist WAHA_C2Y_OUT_DIR=…/out WAHA_C2Y_SKIP_SMOKE=1 \
  ./build-waha-c2y-rich.sh autonomia-waha-c2y-rich:2026.9.2-c2y-rich-3
  ```

- Imagem: `autonomia-waha-c2y-rich:2026.9.2-c2y-rich-3`, linux/amd64, **120 camadas** (28 da base e 92 de COPY). O limite do overlay2 é 128: sobram 8. Um pacote futuro com mais de 4 JS novos precisa juntar os COPY (por exemplo, um COPY por diretório).
  - ID local (índice OCI): `sha256:9ee4d8886d7cf22c9e6267990a3980001c3c8244def4cbedf1ebda16f488cf70`;
  - manifest amd64: `sha256:366af7ebcfe72d6d2e62b1ed80adbefbae0591f9cdf131d8b8b4d8c02b6d8c7f`;
  - config digest: `sha256:1ca4a90407f37aa7d36502939e8201bc5a741c9a849c51ce1b7c78b64344e545`;
  - LABELs: `autonomia.patch=c2y-rich-3`, `autonomia.patch-sha256=980e37b8…a9d2`, `base-digest`, `base-ref`, `base-image-id`, `waha-sha`, `waha-tag`, `issue=chat#1709`.
- Os 47 arquivos foram conferidos dentro da imagem pelo script e de novo à parte (`docker create` + `docker cp`): 47 hashes certos e os 45 `.map`.
- Tarball: `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-3.tar`, 2269912064 bytes, sha256 `5a566498e509efab431ec4e83468fb6aa473bdc14acdb67263bd1f38f66588b4`.
- A imagem e o tarball da 2b continuam no M2 (rollback).

## Para ligar no canário (só com OK do Rodrigo)

- **Pré-requisito no chat2you, antes de ligar a flag `whatsapp_rich_native`:** gravar o dono do token em cada caixa WAHA
  da conta (`account_token_owner_user_id` em `channel_api.additional_attributes`; operação 8, `psql` com backup antes).
  Com a flag ligada, o chat2you só aceita as chaves `waha_*` de quem é esse dono; sem o registro, não aceita de
  ninguém, nem de administrador, e tudo chega como texto comum (com um `Rails.logger.error` por caixa por hora, só com
  os ids). Consulta para rodar antes de ligar:
  ```sql
  -- só leitura, só ids: caixas WAHA das contas piloto sem o dono do token (troque a lista de contas se for outra)
  SELECT i.account_id, i.id AS inbox_id, c.id AS channel_api_id
  FROM inboxes i
  JOIN channel_api c ON c.id = i.channel_id
  WHERE i.channel_type = 'Channel::Api'
    AND i.account_id IN (1, 16, 18)
    AND c.additional_attributes ->> 'provider' = 'waha'
    AND COALESCE(c.additional_attributes ->> 'account_token_owner_user_id', '') = ''
  ORDER BY i.account_id, i.id;
  -- precisa voltar 0 linhas antes de ligar a flag nessas contas
  ```

- Ordem: primeiro o PR do chat2you que tira e transforma as chaves novas; depois a troca da imagem. Um chat2you sem o PR guarda as chaves `waha_*` em `content_attributes` sem efeito na tela.
- `WAHA_C2Y_MEDIA_RETRY=true` só depois da decisão (b). Sem a variável, o motor se comporta como a 2b nesse ponto.
- A sessão precisa receber o evento `event.response`: a lista de eventos do app muda com a imagem nova (`ListenEventsForChatWoot`).
- Rollback (para a 2b ou para a base de produção), tempo estimado e conferência de saúde: seção **ROLLBACK da imagem**, mais abaixo; vale para a c2y-rich-3. Na conferência, o `/api/server/version` da 2b mostra `"patch":"c2y-rich-2"` e o da base não tem o campo `autonomia`.

## O que NÃO foi validado na rodada 2

- Nada com WhatsApp, Chatwoot, Redis ou BullMQ de verdade: handlers testados com dublês. Em aparelho falta ver: PTT, álbum, localização (fixa e ao vivo), contato, citação de mensagem antiga, mídia que falha, apagada, temporária (24 h / 7 dias / desligada), figurinha (estática, animada, Lottie), visualização única, encaminhada (score), áudio ouvido (`PLAYED`), pedido, botão de link (com e sem imagem) e evento com as três respostas.
- O formato real da chave do `event.response` no GOWS (a perspectiva do item 4 dos desvios) foi lido do código, não visto em evento real; os dois lados estão cobertos.
- `link-custom-preview` e `events` no GOWS 2026.9.2: lidos do código-fonte (`chatting.controller.ts`, `events.controller.ts`, `session.gows.core.ts`), não chamados.
- Smoke de execução amd64 (`/api/server/version`, vazamento no log): o daemon do M2 é aarch64. Fica para o canário.
- Item 11, parte do motor (`c2y.message.unavailable`): não implementado (desvio 6).

## Histórico: c2y-rich-2 (revisão 2b)

- Patch: `waha-2026.9.2-c2y-rich-2b.patch`, sha256 `ec2861d600ba74377bd458f059b47a9951e4a492682f465688a1dbe12eefb52c` (47 arquivos). Contém o c2y-rich-1 inteiro mais o c2y-rich-2, já com as correções da revisão (revisão **2b**, abaixo).
- A revisão anterior do c2y-rich-2 (patch `7164eecd…7626`, imagem `…:2026.9.2-c2y-rich-2`, tarball `8bbe0262…1875`) fica **substituída**: não usar em deploy.
- Patch anterior (c2y-rich-1, sha256 `cf250286…b52e`): guardado no M2 como `waha-2026.9.2-c2y-rich-1.patch`, para rollback de código.
- `/api/server/version` ganha `autonomia = {patch:'c2y-rich-2', rich_native:['options','location','contact','poll'], list_reply:true, poll_vote:true, reactions:true, edit:true, media_as_media:true, format:'c2y-1'}`.

## Revisão 2b: achados da revisão do conector (todos corrigidos)

1. **Voto retirado pode cair em `poll.vote.failed`** (baixo, plausível). O GOWS separa os votos por `!!payload.vote.selectedOptions` (`session.gows.core.ts:~821`); se o Go serializar a lista vazia como `null`, o voto retirado vira `poll.vote.failed`. Correção: o conector também ouve `poll.vote.failed` e manda para a mesma fila e o mesmo handler. O handler não muda: só age em enquete nossa (id determinístico), e sem opções o conteúdo é "Voto retirado". O motor não foi alterado, então os webhooks de outros sistemas continuam recebendo os mesmos eventos. Risco residual: um voto que o motor de fato não conseguiu decifrar, numa enquete nossa, também aparece como "Voto retirado". É improvável, porque a enquete foi criada pela própria sessão (a chave está no store dela). Teste em aparelho 4 confirma o formato real.
2. **Nota de erro de reação/edição em mensagem recebida** (baixo, plausível). O reporter copiava `body.message_type`; com o alvo `incoming`, a nota privada sairia como `incoming`. Correção: `ChatWootInboxC2yReactionConsumer` e `ChatWootInboxC2yEditConsumer` sobrescrevem `ReportErrorForMessage` e `ReportErrorRecovered` e passam uma cópia do corpo com `message_type: 'outgoing'` (`ReportBody`). O corpo do job não muda e os outros consumidores ficam iguais.
3. **Eventos `c2y_*` sem assinatura** (baixo). Correção: os dois eventos só são aceitos com a assinatura que o chat2you já põe no webhook da caixa (`Webhooks::Trigger`, `X-Chatwoot-Timestamp` e `X-Chatwoot-Signature: sha256=HMAC-SHA256(secret da caixa, "<ts>.<corpo cru>")`).
   - O corpo cru vem do `verify` do `json()` em `main.ts` (`apps/chatwoot/api/rawbody.ts`), guardado só para `/webhooks/chatwoot/...`. Nenhuma outra rota muda.
   - O secret é lido da API do Chatwoot (`GET /api/v1/accounts/:conta/inboxes/:caixa`, campo `secret`) com o token do app, em cache por 5 min por app; uma assinatura que falha relê o secret no máximo uma vez a cada 30 s (troca de secret sem martelar o Chatwoot). Janela de relógio: 300 s para os dois lados. Comparação em tempo constante.
   - Sem assinatura válida: 401 e nada na fila. Sem secret legível (token sem papel de administrador, ou Chatwoot fora): 401 também, fechado. O log leva só o id do app; nunca o secret, a assinatura ou o corpo.
   - `message_created`, `message_updated` e os outros eventos seguem sem checagem, como antes.
   - **Pré-requisito no canário:** o token do app de cada caixa WAHA precisa ser de administrador (é o que já é exigido para criar e configurar a caixa). Conferir lendo a caixa com esse token e vendo se o campo `secret` vem preenchido (sem imprimir o valor). Caixa sem `secret` no chat2you não assina o webhook, e reagir/editar por ela vai dar 401.
   - **Ação no chat2you:** a coluna `channel_api.secret` entrou em `20260324070828_add_secret_to_channel_api.rb` **sem preencher as caixas antigas** (o `has_secure_token` só gera na criação). Caixa WAHA criada antes disso tem `secret` nulo. O `Waha::RichNative::MessageActions` precisa garantir o secret antes de mandar o evento (gerar quando vazio) ou esconder Reagir/Editar nessa caixa; senão o atendente reage e nada sai.
4. **Download sem teto na conversão de imagem** (baixo). Correção: `FetchLimited` (axios com `maxContentLength`/`maxBodyLength` de 16 MB, o limite de mídia do WhatsApp; o download é cortado durante o streaming) e `sharp(input, { limitInputPixels: 50_000_000 })` (cobre fotos de 48 MP). Acima de qualquer um dos dois, cai no `sendFile`, como hoje. Mantidos o mesmo agente TLS e o User-Agent do `fetchBuffer`.

## Regra que o conector segue

O conector roda para todas as contas. Por isso, na entrada (WhatsApp para Chatwoot), ele **não muda o que já manda**: mesmo `content`, mesmo `message_type`, mesmo `private`, mesmas mensagens. Ele só acrescenta chaves próprias em `content_attributes`. Quem decide a apresentação nova é o chat2you, e só com a flag `whatsapp_rich_native` ligada. Sem a flag, o chat2you tira as chaves e a mensagem fica igual à main.

Na saída, todo comportamento novo depende de uma chave que o chat2you só manda com a flag (`waha_native.kind = sendPoll`, `waha_text`, `waha_media_as_media`) ou de um evento novo (`c2y_message_reaction`, `c2y_message_edit`). Sem elas, o caminho é o de hoje, linha por linha.

## O que muda, item por item

**1. Enquete.**
- Saída: `waha_native.kind = 'sendPoll'`, payload `{poll:{name, options, multipleAnswers}}`. Do payload só se copiam esses três campos; `chatId` e `session` vêm do conector. Vai por `POST /api/sendPoll` com id determinístico (`DeterministicMessageId(sessão, id do Chatwoot, 'sendPoll')`) e `reply_to`. Recusa 4xx/501 manda o texto uma vez; 5xx ou timeout vira `UnrecoverableError`, como as outras nativas.
- Entrada: o conector passa a ouvir `poll.vote` e `poll.vote.failed` (fila nova `chatwoot.waha | poll.vote`, a mesma para os dois). Ele só cria mensagem quando a enquete está no mapeamento **e** o id dela é o determinístico desta sessão. Fora disso (enquete feita no celular, de outra sessão, mensagem comum), o voto é ignorado, como na main.
- A mensagem criada é INCOMING, não privada, na conversa da enquete: `content` = títulos separados por vírgula (ou "Vote removed" / "Voto retirado"), `content_attributes = {in_reply_to: <enquete>, waha_poll_vote: {poll_message_id, options:[títulos], vote_id, timestamp}}`. O voto é mapeado; um retry não cria a mensagem duas vezes.
- Decisão própria: voto com `fromMe` (o celular da empresa votando na própria enquete) é ignorado, porque não é resposta do cliente.
- O texto do voto retirado está em `en-US.yaml` e `pt-BR.yaml` (`whatsapp.to.chatwoot.poll.vote.removed`). Os outros 16 idiomas não têm a chave e o loader não tem fallback, então o código cai para o inglês. Por isso o overlay copia também esses dois YAML.

**2. Foto e vídeo sempre como mídia** (só com `content_attributes.waha_media_as_media === true`).
- Imagem fora de jpeg/png: GIF vai por `sendVideo` com `convert:true` (o ffmpeg do motor gera o mp4). As outras (webp, bmp, tiff, avif, heic) são baixadas pela url (`FetchLimited`: mesmo TLS e User-Agent do `fetchBuffer` do motor, com teto de 16 MB), convertidas com `sharp(..., {limitInputPixels: 50 MP}).rotate().jpeg({quality:85})` e enviadas por `sendImage` em base64, com nome `.jpg`, legenda, `reply_to` e menções. Se baixar ou converter falhar, cai no `sendFile` de hoje e o log leva só a classe do erro.
- Vídeo fora de mp4: `sendVideo` com `convert:true`.
- jpg, png e mp4 seguem idênticos. Sem a chave, webp e mov continuam indo como arquivo.
- A imagem de produção tem `sharp 0.35.3` com `@img/sharp-linux-x64` e `sharp-libvips-linux-x64`, e tem `/usr/bin/ffmpeg` (conferido com `docker cp` na base).

**3. Híbrido (citar e apagar).** Não se aplica ao conector.

**4. Ligação.** `call.received`, `call.accepted` e `call.rejected` mantêm `content` e `private` e acrescentam `content_attributes.waha_call = {call_id, event:'received'|'accepted'|'rejected', is_video, by_me, reason}`. `by_me` é o mesmo cálculo que já decidia a nota privada do rejected (Tag `reject`, Reason `rejected_elsewhere`, ou `api`); nos outros dois é `false`. `reason` é `_data.Reason` quando é texto, senão `null`.

**5. Tipo desconhecido.** A nota privada fica igual e ganha `content_attributes.waha_unknown = {content_type, from_me}`. `content_type` vem de `getContentType(normalizeMessageContent(proto))` do Baileys, dentro de try/catch: se falhar, sai `null` e um `warn` só com a classe do erro.

**6. Reações.**
- Entrada: a mensagem "Reagiu com" fica igual e ganha `content_attributes.waha_reaction = {emoji ('' = removida), reacted_wa_id, from_me}`. O `in_reply_to` continua apontando a mensagem reagida.
- Saída: evento `c2y_message_reaction` (`...webhook_data, c2y_reaction:{emoji}`), tratado pelo controller **antes** dos filtros de incoming e de eco, porque o alvo pode ser mensagem do cliente. Ignora nota privada e o chat de comandos, confere app e sessão (404 senão) e exige a assinatura HMAC da caixa (401 senão; ver revisão 2b). Fila `chatwoot.inbox | c2y_message_reaction`. O handler pega a primeira parte mapeada e chama `PUT /api/reaction` com `SerializeWhatsAppKey`. Sem mapeamento: `UnrecoverableError`, e o reporter posta a nota de erro na hora, sempre como nota privada de saída (também na edição). Emoji precisa ser texto de até 32 caracteres; payload inválido é ignorado com `warn`.

**7. Edição.**
- Entrada: a mensagem "Editado no WhatsApp" fica igual e ganha `content_attributes.waha_edit = {text, edited_wa_id, from_me}`. `text` já está em markdown do Chatwoot (`WhatsappToMarkdown`).
- Saída: evento `c2y_message_edit` (`c2y_edit:{waha_text}`), com o mesmo tratamento do controller. Fila `chatwoot.inbox | c2y_message_edit`. Exige exatamente 1 parte mapeada; senão `UnrecoverableError`. Chama `PUT /api/{sessão}/chats/{chat}/messages/{id}` com o `chat_id` gravado no mapeamento, `text = waha_text` e o link preview da config da caixa. Texto vazio ou maior que 65536: ignorado com `warn`.

**8. Formatação.** Quando `content_attributes.waha_text` é texto, ele vai como está, sem `MarkdownToWhatsApp`; menções de grupo são lidas sobre ele, e a legenda do anexo único usa o mesmo texto. Sem a chave, o `MarkdownToWhatsApp` de hoje. Nenhuma regex nova no conector.

## Arquivos que mudam

Fonte (47): `WAHASelf.ts` (sendPoll, setReaction, editMessage), controller do webhook, `main.ts` (só o `verify` do `json()`), `app.module.ts`, `QueueName.ts`, `QueueRegistry.ts`, `QueueManager.ts`, `ChatWootQueueService.ts`, `ChatWootWAHAQueueService.ts`, `message_created.ts`, `waha/base.ts`, os 3 de chamada + `call.0.base.ts`, `message.any.ts`, `message.reaction.ts`, `MessageEdited.ts`, `UnsupportedMessage.ts`, `version.ts`, `environment.dto.ts`, os 2 YAML, e os novos `c2y_actions.ts`, `poll.vote.ts`, `UnknownContentType.ts`, `actions.ts`, `hints.ts`, `media.ts`, `c2y.signature.ts`, `rawbody.ts`. Mais os do c2y-rich-1 e 12 arquivos de teste.

Dist (35): lista completa em `dist-sha256.txt`, no formato `antes depois caminho`; arquivo novo traz `NEW` em "antes". São 33 JS (cada um com `.map`) e 2 YAML (sem `.map`). Os `*.test.js` não entram. O script copia `.map` só para `.js`. A lista foi conferida contra o dist inteiro: comparando `dist` com o build da tag limpa (`dist-base`, sem `.map`, `.d.ts` e testes), mudam exatamente 25 arquivos e surgem exatamente 10; nenhum some.

## Script `build-waha-c2y-rich.sh`

Mesmo processo do c2y-rich-1: base fixada por digest ou image ID (sem pull), conferência dos 25 arquivos originais na base e dos 10 novos ausentes, dist conferido contra os hashes revisados, overlay só com `FROM`, `COPY` e `LABEL`, conferência dentro da imagem com `docker create` + `docker cp`, `docker save` e `.sha256`. Na revisão 2b mudou só a tabela de hashes (mais `main.js`, `c2y.signature.js` e `rawbody.js`) e o comentário do cabeçalho. `main.js` da base (`c558d676…dc01`) foi conferido igual ao do build da tag limpa antes de entrar na tabela.

## Validação feita (no M2, 16/10/2026, revisão 2b)

- `tsc --noEmit`: 0 erros. `yarn build`: ok. `oxlint --deny-warnings` nos 45 `.ts` tocados: 0 avisos, 0 erros. `prettier` nos arquivos tocados, diff relido.
- Suíte unit completa (`jest --selectProjects unit`): 43 suítes, 478 testes; 10 falham em 4 suítes (PixMessage, message.ack.utils, PhoneNumbersCacheRepository, session.abc). São exatamente os mesmos 10 da tag limpa e da revisão anterior (`diff` dos nomes vazio).
- Testes das 13 suítes do pacote: 204, todos passando. Novos na 2b:
  - `c2y.signature` (26): vetor gerado com `OpenSSL::HMAC` do Ruby sobre JSON com escapes do Rails e UTF-8; janela de 300 s para os dois lados; recusa por secret errado, nulo ou vazio, corpo alterado, sem corpo cru, timestamp antigo, futuro, não inteiro ou com espaço, sem prefixo, truncada, hex maiúsculo, header repetido; cache por app, releitura depois de 5 min, troca de secret relida uma vez após 30 s, sem martelar o Chatwoot em assinatura inválida, token sem admin e Chatwoot fora = fechado; `rawBody` só nas rotas `/webhooks/chatwoot/`.
  - `chatwoot.webhook.c2y2.e2e` (5): app Nest de verdade por HTTP, com o mesmo `json({limit, verify})` do `main.ts` antes do parser padrão do Nest: assinado = 201 e na fila; sem assinatura, outro secret ou corpo trocado depois de assinar = 401 e nada na fila; `message_created` sem assinatura continua aceito.
  - controller (+5): verificador recebe config do app, corpo cru e headers; `invalid` e `no-secret` = 401; app desconhecido = 404 antes da assinatura; outros eventos não passam pela assinatura.
  - `c2y_actions` (+5): reação e edição sobre mensagem `incoming` geram nota privada `outgoing` (erro e recuperação), sem mudar o corpo do job.
  - `poll.vote` (+5): formato do `poll.vote.failed` (`selectedOptions` `null`/ausente) em enquete nossa = "Voto retirado" mapeado; em enquete do celular = ignorado; o conector ouve os dois eventos e os dois vão para a fila `chatwoot.waha | poll.vote`.
  - `media` (6): download dentro do teto passa; acima é cortado durante o streaming (servidor local sem `Content-Length`); teto de pixels explícito e abaixo do padrão do sharp; imagem acima do teto recusada (sharp real).
- Mutação (2b): tirar `POLL_VOTE_FAILED` da escuta, o `ReportBody`, o `if (verdict !== 'ok')`, a janela de tempo ou os tetos do download/sharp faz os testes correspondentes falharem (1, 5, 5, 2 e 2 falhas). Os arquivos foram restaurados e conferidos por sha256 contra a cópia revisada.
- Sobre o dist: `validate/r2-real-baileys.js` com o Baileys real continua 14 de 14 e `listreply-real-baileys.js` 8 de 8; o `c2y.signature.js` compilado aceita o vetor do Ruby; `media.js` compilado expõe 16777216 bytes e 50000000 pixels.

## Imagem construída (M2, 16/10/2026, revisão 2b)

- Base: a mesma de produção, `devlikeapro/waha-plus@sha256:ac5d6c13…9598` (ID local `sha256:7179f432…aff4`). O passo 1 passou: os 25 arquivos originais batem com "antes" e os 10 novos não existem nela.
- Chamada:

  ```sh
  WAHA_C2Y_BASE=sha256:7179f432b837e5f902f49005ec5ca762bf5fbc09cf2b8538af95a077e6d5aff4 \
  WAHA_C2Y_BASE_SOURCE=devlikeapro/waha-plus@sha256:ac5d6c131155df16e4a29c29efdbdf977788a0a4908dbe9d8edf4366202e9598 \
  WAHA_C2Y_DIST_DIR=…/waha/dist WAHA_C2Y_OUT_DIR=…/out WAHA_C2Y_SKIP_SMOKE=1 \
  ./build-waha-c2y-rich.sh autonomia-waha-c2y-rich:2026.9.2-c2y-rich-2b
  ```

- Imagem: `autonomia-waha-c2y-rich:2026.9.2-c2y-rich-2b`, linux/amd64, **96 camadas** (28 da base e 68 de COPY). O limite do overlay2 é 128.
  - ID local (índice OCI): `sha256:d16836bece76cf04f2a981b65a6e0a6439bb7b7e0a800c3ee3a46a07982f458e`;
  - manifest amd64: `sha256:8b74278d8b243f1bf71b54b31c44919d809d42bd36f43eb62ce7a8f1eb3bbcf8`;
  - config digest: `sha256:a0758fa4ea26278e221e179a653f3594a927206ec22307cbb48275220efa3d4f` (é o image ID depois de um `docker load` num host com store clássico);
  - LABELs: `autonomia.patch=c2y-rich-2`, `autonomia.patch-sha256=ec2861d6…b52c`, `base-digest`, `base-ref`, `base-image-id`, `waha-sha`, `waha-tag`, `issue=chat#1709`.
- Os 35 arquivos foram conferidos dentro da imagem pelo script, e cada JS tem o `.map`.
- Tarball: `out/autonomia-waha-c2y-rich_2026.9.2-c2y-rich-2b.tar`, 2269844992 bytes, sha256 `bd57c4c771a4412658e93d72738c4058c1fd5bfd8981c648475f9cf7fe577863`. A imagem e o tarball da revisão anterior (`…-c2y-rich-2`) e os do c2y-rich-1 continuam no M2; os da revisão anterior não devem ser usados.

## Ordem de deploy (do contrato)

O PR A do chat2you (entrada e travas) precisa estar no ar **antes** da troca da imagem. Sem ele, um chat2you sem o PR recebe as chaves novas e não as tira (elas ficam gravadas em `content_attributes`, sem efeito na tela; o conteúdo continua igual). Rollback de código: da c2y-rich-5 para a c2y-rich-2b ou para a base de produção, como na seção **ROLLBACK da imagem** (abaixo). A c2y-rich-1, a 3, a 3b, a 3c e a 4 não são destino de rollback (substituídas; a 3c e a 4 também estão no limite de camadas ou acima dele).

### Docker temporário no M2 (para remover depois)
Tudo foi instalado em espaço de usuário, sem sudo:
- lima `v2.2.1`: confere com o SHA256SUMS do release;
- colima `v0.10.3`: confere com o `.sha256sum` do release;
- docker CLI `29.9.1`, estático: o site não publica checksum, então o mesmo sha256 (`7f2c1637…8460`) foi baixado no M2 e no M4 e comparado;
- buildx `v0.38.0`: confere com o digest do asset no GitHub. O `checksums.txt` do release não lista binários darwin.

Para remover, nesta ordem:
1. `colima stop && colima delete`;
2. apagar `~/.colima` (5,6 GB: VM e imagens);
3. apagar `~/opt/c2y-docker` (330 MB: binários, `docker-config` e o `env.sh`).

`~/.docker` não foi criado. Para usar o docker: `. ~/opt/c2y-docker/env.sh`. O colima ignorou `COLIMA_HOME` e usou `~/.colima`.


## ROLLBACK da imagem (só documentação; executar só com OK do Rodrigo)

Estado lido em 16/10, só leitura, no manager `autonomia`:
- o serviço `waha_waha-plus` é do stack `waha`, `replicated 1/1`;
- a imagem atual é `devlikeapro/waha-plus@sha256:ac5d6c13…9598`;
- não há healthcheck na imagem nem no serviço;
- o update é `stop-first`, com `FailureAction=rollback` e `Monitor=5s`;
- o rollback é `stop-first`, com `FailureAction=pause`.

Como é uma réplica só com `stop-first`, a troca de imagem (para frente ou para trás) derruba o WAHA por alguns instantes. Repita o processo em cada motor que receber a imagem c2y.

**Antes do deploy**, guarde o spec atual no manager:

```sh
docker service inspect waha_waha-plus > /tmp/waha_waha-plus_spec_$(date +%Y%m%d%H%M%S).json
```

O arquivo tem env, então ele fica só no host e não é impresso.

**Passo 0 do rollback: no chat2you, antes do `docker service update`.** Sem ele, o chat2you continua achando que o motor manda nativo e tem reagir/editar: depois da troca, enquete, botão de link e evento seriam mandados a um motor que não os conhece, e a reação ou edição feita pelo painel se perderia.

1. Tire o motor da lista **ou** desligue a flag:
   - tirar a URL do motor de `WAHA_RICH_NATIVE_ENGINES` (env do chat2you, web **e** worker, nas duas stacks que usam o motor). Vale depois que os processos sobem com o env novo. Sem o motor na lista, `Waha::EngineCapabilities.engine_for` não acha motor, e a caixa sai em texto;
   - ou desligar a flag `whatsapp_rich_native` nas contas que usam o motor.
2. Apague no Redis do chat2you o cache de capacidade desse motor. As chaves do código (`app/services/waha/engine_capabilities.rb`) são `waha/engine_capabilities/<motor>` (`cache_key`) e `waha/engine_capabilities/actions/<motor>` (`actions_cache_key`). Duas observações:
   - `<motor>` é a URL como está em `WAHA_RICH_NATIVE_ENGINES`, sempre **com a barra final** (`engines` faz `"#{url.chomp('/')}/"`). Exemplo: `waha/engine_capabilities/https://motor.exemplo/`;
   - o `cache_store` de produção é `redis_cache_store` com `namespace: 'cache'` (`config/environments/production.rb`), então no Redis a chave real tem o prefixo `cache:`.

   ```sh
   # dentro de um container que já tem o REDIS_URL do chat2you; a senha nunca vai para o terminal
   redis-cli -u "$REDIS_URL" DEL \
     "cache:waha/engine_capabilities/<motor>/" \
     "cache:waha/engine_capabilities/actions/<motor>/"
   # precisa responder (integer) 2 na primeira vez; 0 = a chave não estava lá (confira a URL e a barra)
   ```

   Sem apagar, o valor antigo vale até o `CACHE_TTL` (10 min). Isso pesa sobretudo no rollback parcial, em que o motor **continua** na lista: o cache diria `link_button` e `event` até o próximo `EngineCapabilitiesRefreshJob` (a cada 5 min) ler a versão da 2b.
3. Só então troque a imagem, abaixo.

**Mensagens já marcadas como apagadas:** continuam fora da IA depois do rollback (a regra da apagada vale em qualquer
caixa, com ou sem a flag). É intencional, o cliente apagou de verdade: não limpe `deleted_by_contact_at`.

**Comando de rollback**, no manager do Swarm de cada motor:

```sh
docker service update \
  --image devlikeapro/waha-plus@sha256:ac5d6c131155df16e4a29c29efdbdf977788a0a4908dbe9d8edf4366202e9598 \
  --with-registry-auth \
  waha_waha-plus
```

- O digest é fixo e a imagem já está no nó, então não há pull. O `--with-registry-auth` só cobre o caso de a tarefa cair em outro nó.
- Esse comando é o rollback **total, da c2y-rich-5 para a base**. Perde-se tudo do conector: nenhuma chave `waha_*` na entrada, nada nativo na saída (lista, localização, contato, enquete, link, evento), sem voto, sem resposta a evento, sem reagir/editar pelo painel, sem aviso de visualização única. O que já está no Chatwoot fica como está. Por isso o passo 0 tira o motor da lista **antes**. Na conferência, o `/api/server/version` da base não tem o campo `autonomia`. A opção `c2yViewOnceNotice` gravada no app fica no banco; a base não a lê.
- **Rollback parcial, da c2y-rich-5 para a c2y-rich-2b** (96 camadas, dentro do limite): `docker load -i autonomia-waha-c2y-rich_2026.9.2-c2y-rich-2b.tar` no nó (conferir antes o sha256 `bd57c4c7…7863`), depois `docker service update --image autonomia-waha-c2y-rich:2026.9.2-c2y-rich-2b waha_waha-plus`. Mesmo tempo de troca do rollback total. Faça o passo 0 também, com o item 2 pelo menos: o motor pode continuar na lista, mas o cache precisa ser lido de novo.
  - **Fica:** lista, localização e contato nativos e a resposta da lista; enquete e voto; reagir e editar pelo painel (com a assinatura HMAC); foto e vídeo como mídia; texto pré-formatado (`waha_text`); `waha_call`, `waha_unknown`, `waha_reaction` e `waha_edit` sem `timestamp`.
  - **Perde-se:**
    - as chaves da rodada 2 (`waha_media`, `waha_album`, `waha_location`, `waha_contacts`, `waha_quote`, `waha_media_failed`, `waha_revoke`, `waha_context`, `waha_order`, `waha_unknown.gif`, `waha_event_response`) e o `c2y_played_at`;
    - o botão de link e o evento na saída. O `/api/server/version` da 2b diz `rich_native: ['options','location','contact','poll']`, e o chat2you deixa de oferecê-los quando o cache é lido de novo. Um evento ou link já enviado continua no WhatsApp, mas as respostas a eventos deixam de chegar;
    - as correções da 3b: evento só se foi o conector que mandou, falha de download só com `media.error`, `from_me` sempre presente, e temporária `null` quando a mensagem não diz;
    - o aviso de visualização única e o `waha_view_once_resolved`. Avisos já criados ficam no Chatwoot. A 2b não tem as guardas da 3d: reagir, editar ou apagar um aviso pelo painel, ou responder citando um, vai ao WhatsApp com o id `…-C2YVO`, que não existe lá. O efeito não foi testado: a resposta citando pode sair sem a citação ou falhar, e a reação ou edição deve gerar a nota de erro. Avise os atendentes das caixas piloto;
    - da c2y-rich-5: o `waha_edit.timestamp` (o chat2you volta a aplicar a edição sem comparar a hora) e a reação e edição na conversa do alvo. Elas voltam para a conversa do contato, e numa conversa antiga resolvida podem abrir conversa nova vazia, como na main.
- A c2y-rich-4 e a 3c **não** são destino de rollback: substituídas, e com 130 e 128 camadas (ver "Camadas da imagem").
- Se a última mudança no serviço tiver sido justamente o deploy da c2y, `docker service rollback waha_waha-plus` volta ao spec anterior. O comando acima é preferível, porque não depende do histórico.
- Portainer: se o stack `waha` é gerido pelo Portainer, volte também a linha `image:` do stack para o digest acima e salve sem "re-pull". Sem isso, o próximo "Update the stack" reinstala a imagem c2y.

**Tempo estimado:** de 1 a 2 minutos até o container novo responder (parar a tarefa, até cerca de 10 s, mais a subida do WAHA, de 20 a 40 s), e de 1 a 3 minutos a mais até as sessões voltarem a `WORKING`.

**Conferência de saúde depois:**

```sh
docker service ps waha_waha-plus --no-trunc --format '{{.Image}} {{.CurrentState}} {{.Error}}' | head -3
# a primeira linha precisa mostrar o digest ac5d6c13… com "Running"

CID=$(docker ps -q --filter label=com.docker.swarm.service.name=waha_waha-plus | head -1)
docker exec "$CID" curl -fsS http://127.0.0.1:3000/ping
# a chave fica dentro do container e nunca aparece no terminal
docker exec "$CID" sh -c 'curl -fsS -H "X-Api-Key: $WAHA_API_KEY" http://127.0.0.1:3000/api/server/version'
# precisa ter "version":"2026.9.2" e "tier":"PLUS", e NÃO pode ter o campo "autonomia"
# (no rollback parcial para a 2b: "autonomia" com "patch":"c2y-rich-2")
docker exec "$CID" sh -c 'curl -fsS -H "X-Api-Key: $WAHA_API_KEY" http://127.0.0.1:3000/api/sessions' \
  | grep -o '"status":"[A-Z_]*"' | sort | uniq -c
# todas as sessões em WORKING
```

- Se o `WAHA_API_KEY` do serviço estiver guardado como hash (`sha512:`), use a chave do cofre em vez dele.
- Depois, mande uma mensagem de teste numa caixa de teste. Uma caixa de cliente real não serve para isso.

## O que NÃO foi validado

- Smoke de execução (`/api/server/version`, vazamento no log): até a c2y-rich-4 não rodou, porque o daemon do M2 é aarch64 e o script pula o smoke. Na c2y-rich-5 rodou com amd64 **emulado** no colima do M2 (ver "Validação c2y-rich-5"). Num host amd64 de verdade (o canário) ainda falta.
- Modo builder do script (node em container, `yarn install --immutable`): não executado. O caminho usado foi o `WAHA_C2Y_DIST_DIR`.
- Nada com WhatsApp, Chatwoot, Redis ou BullMQ de verdade. Os handlers e o reporter foram testados com dublês, e o caminho da BullMQ (UnrecoverableError sem retry) não foi exercitado. Em especial, falta ver em aparelho: o formato real do `poll.vote` do GOWS (lido do código-fonte: `poll.id` serializado e `selectedOptions` com títulos), reação a mensagem do cliente pelo `setReaction` do GOWS, edição pelo `editMessage`, GIF convertido pelo ffmpeg do motor e a citação (`reply_to`) na enquete.
- `sharp` foi exercitado só no darwin do M2. Na imagem ele existe para linux-x64, mas não rodou. HEIC do iPhone: o libvips pré-compilado não decodifica HEVC, então a expectativa é cair no `sendFile` (registrado no log com a classe do erro).
- Retry pelo `message_updated` (`external_error`): o chat2you só põe `waha_text` no `message_created`. Um reenvio pelo painel volta a usar o `MarkdownToWhatsApp`.
- O log `File message sent: … <data_url>` já existia na main e continua. Os logs novos levam só ids (mensagem do Chatwoot, sessão) e classe de erro.
- Revisão 2b: a assinatura foi testada com um vetor do `OpenSSL::HMAC` do Ruby e com HTTP real num app Nest, mas não com o chat2you de verdade mandando `c2y_message_reaction`. No canário: reagir pelo painel numa caixa de teste e ver 201 no log do conector; mudar o secret da caixa e ver a releitura; caixa com `secret` nulo deve dar 401 com o aviso "inbox secret not readable".
- Revisão 2b: o formato real do voto retirado no GOWS (`poll.vote` com `[]` ou `poll.vote.failed` com `null`) segue sem evento real; os dois caminhos estão cobertos. Teste em aparelho 4 decide qual acontece.
- Revisão 2b: o teto de 16 MB e de 50 MP foi testado no darwin do M2; na imagem linux-x64 não rodou.
