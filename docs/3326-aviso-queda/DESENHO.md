# Etapa 4 do #3325: aviso quando o WhatsApp da caixa cai

Primeira metade da Issue #3326: registrar e avisar a queda, e reconectar sem depender só do administrador.
Aprovado por Rodrigo em 03/12/2026. Em `prints/` estão as telas que entraram depois da aprovação: o celular errado, o aviso de outro número e o sino com o nome de quem reconectou. Todos os dados dos prints são inventados.

**Em uma frase:** a cada 10 minutos o painel pergunta ao motor do WhatsApp o estado de todas as caixas. A que ficar fora duas vezes seguidas aparece no menu e na lista, e cada membro e administrador recebe um aviso no sino e um e-mail.

**Duas liberações separadas**
- O aviso de queda vale para todas as contas desde o deploy.
- A reconexão pelo membro da caixa depende da variável `WAHA_RECONEXAO_DO_MEMBRO_CONTAS`: ids das contas separados por vírgula, `all` para todas, vazia para nenhuma. Nasce vazia.

## 1. O tipo novo de aviso exige migration para quem já tem preferências gravadas?

**Para o sino, não. Para o e-mail, só se ele passasse pelas preferências. Por isso ele não passa.**
O registro da queda, sim, precisa de uma tabela nova (seção 2).

| Caminho | O que o código faz | Efeito para quem já existe |
|---|---|---|
| Sino | O aviso aparece para qualquer `Notification` gravada (`app/finders/notification_finder.rb:39-41`). Só `conversation_creation` olha a preferência antes de gravar (`app/builders/notification_builder.rb:27`). | Funciona sem migration. |
| E-mail e push pela notificação | Cada tipo é um bit em `notification_settings` (`app/models/notification_setting.rb:30-34`). A entrega só sai com o bit ligado (`app/models/notification.rb:193-206` e `:208-214`). Quem já existe tem o bit do tipo novo desligado. | Só com migration de dados, como em `db/migrate/20260701000001` e `20261004220000`. |
| E-mail direto | `AdministratorNotifications::ChannelNotificationsMailer` já avisa queda de Facebook, Instagram, TikTok, WhatsApp oficial e e-mail sem olhar preferência (`app/models/concerns/reauthorizable.rb:60-62` e `:91-101`). | Funciona sem migration. |

**O que foi feito**
- Tipo novo `whatsapp_conexao: 16`, com módulo próprio no molde de `app/models/carteira/notificacao_da_renovacao.rb`: título, texto e entrega só no painel.
- E-mail pelo `ChannelNotificationsMailer`, um por pessoa, no idioma da conta. O texto muda conforme a pessoa pode ou não reconectar.
- Sem push. Os critérios da etapa pedem sino e e-mail.
- O aviso não entra na tela de preferências. São no máximo dois e-mails por queda.

**Cuidados que o código mostrou**
- A lista do sino chama `primary_actor.push_event_data` sem conferir se o ator existe (`app/views/api/v1/accounts/notifications/index.json.jbuilder:17`). Se a caixa for apagada e o aviso ficar, a lista inteira da pessoa dá erro. O registro da conexão apaga os avisos dele junto.
- O lembrete substitui o primeiro aviso, porque tem o mesmo ator (`app/jobs/notification/remove_duplicate_notification_job.rb:12-17`). A pessoa vê um aviso por caixa.
- O cartão do sino põe em negrito tudo até o primeiro `:` (`InboxCard.vue`, `messageParts`). Por isso o texto começa com "Nome da caixa:" e a hora é "14h05".
- Marcar como lido pelo ator só aceita `Conversation`. O tipo novo entra em `LIDOS_PELO_ID` (`store/modules/notifications/actions.js:5`).
- O rodapé do modelo de e-mail é fixo em inglês (`app/views/layouts/mailer/base.liquid:123`). O e-mail novo passa o rodapé traduzido, e os outros e-mails ficam como estão.

## 2. A tabela `waha_conexoes` (migration `20261203150017`)

Uma tabela nova e vazia. Nada é alterado nas existentes, e não há preenchimento de dados.

**`waha_conexoes`**: uma linha por período de conexão da caixa.

| Coluna | O que guarda |
|---|---|
| `account_id`, `inbox_id` | Não nulas. Chave estrangeira com cascata. |
| `conectada_em` | Última conferência em que a caixa estava conectada. Vazia: nunca foi vista conectada. |
| `caiu_em` | Primeira conferência em que a caixa estava fora. |
| `confirmada_em` | Segunda conferência seguida fora. A partir daqui é queda. |
| `avisada_em`, `lembrada_em` | Reserva do aviso e do lembrete, para cada um sair uma vez só. |
| `voltou_em` | Fim da queda. Fecha a linha e abre outra. |
| `conector_desligado_em` | Preenchida enquanto um membro reconecta e o número do celular não foi conferido (seção 4). |
| `reconectada_por_id` | Quem pediu a reconexão. O sino diz o nome. |

- Índice único em `inbox_id` onde `voltou_em` é nulo: uma linha aberta por caixa.
- Índices em `(inbox_id, caiu_em)` e `account_id`.
- `down`: remove a tabela.
- Entra também em `Autonomia::ExclusaoDaConta::ETAPAS`, cobrado pelo `exclusao_da_conta_spec`.

**Por que não em `channel_api.additional_attributes`:** vários caminhos leem e regravam esse JSON inteiro, por exemplo `invite_connections_controller.rb` (`mark_connected!`) e `existing_inbox_migration_executor.rb:80-81`. Uma gravação ao mesmo tempo apagaria o registro da queda. E o critério pede cada queda, não só a última.

**O que a etapa 5 usa:** início em `conectada_em`, que é sempre antes da queda real, e fim em `voltou_em`. A sobra de até 10 minutos em cada ponta depende do reconhecimento de mensagem repetida, que já é critério da etapa 5.

## 3. Tabela de estados

A rotina roda a cada 10 minutos com um pedido só ao motor (`Waha::Client#list_sessions`, `app/services/waha/client.rb:53`). Só `WORKING` conta como conectada.
`STARTING`, `SCAN_QR_CODE`, `FAILED` e `STOPPED` contam como fora.

| Estado | Como a rotina reconhece | O que grava | Menu | Faixa na lista da caixa | Sino e e-mail |
|---|---|---|---|---|---|
| **Conectada** | `WORKING` | Atualiza `conectada_em` | Sem sinal | Sem faixa | Nada |
| **Uma falha** | Fora na primeira conferência | `caiu_em` | Sem sinal | Como hoje: aparece se o motor disser na hora que está fora, sem "desde" | Nada |
| **Queda confirmada** | Fora em duas conferências seguidas, com pelo menos 9 minutos entre elas | `confirmada_em` e `avisada_em` | Sinal vermelho | "WhatsApp desconectado" e, na linha de baixo, "Desde ontem, às 14h05" | Um aviso para cada membro da caixa e administrador |
| **Lembrete** | Ainda fora 24 horas depois do aviso | `lembrada_em` | Sinal | Igual | Um lembrete, que substitui o aviso no sino. Depois dele, nada mais nesta queda |
| **Volta** | `WORKING`, pela rotina ou pela tela de reconexão, o que vier primeiro | `voltou_em` e uma linha nova | Some | Some | Nenhum aviso novo. O texto no sino passa a dizer que reconectou, e ele fica como lido |
| **Oscilação** | Uma falha e, na conferência seguinte, `WORKING` | Limpa `caiu_em` | Sem sinal | Sem faixa | Nada |
| **Servidor inteiro fora** | O motor não responde, responde com erro ou devolve lista vazia | Não confirma nada. Apaga as falhas ainda não confirmadas | Como estava | Como hoje: sem faixa, porque não há resposta | Nada. Lembrete espera a próxima conferência válida |
| **Reinício ou troca de versão do motor** | Mais da metade das caixas que estavam conectadas, e pelo menos três, cai na mesma conferência. Logo depois de ligar, o motor lista como `STOPPED` as sessões que ainda não subiram (`manager.core.ts:523-545`) | Registra início e fim de cada caixa | Sem sinal enquanto durar | Como hoje | Segurados. Quando a maioria volta, quem ficou fora passa de novo por duas conferências. Se a maioria não voltar em uma hora, não é reinício: cada caixa que continua fora ganha sinal e aviso, perto de 1h20 depois da queda. Erro no log para a operação |
| **Já estava fora no lançamento** | Fora e `conectada_em` vazia | `caiu_em` e `confirmada_em`, sem data conhecida de queda | Sinal | "WhatsApp não conectado", sem data, botão "Conectar". Fora da lista geral | Nunca, até a caixa ser vista conectada uma vez |
| **Caixa nova esperando o primeiro QR Code** | Igual à anterior | Igual à anterior | Sinal | "WhatsApp não conectado", sem data, botão "Conectar". Fora da lista geral | Nunca |
| **Sessão parada** | `STOPPED` só nesta caixa | Igual a qualquer queda | Sinal | Igual à queda confirmada | Igual à queda confirmada. O religar do convite passa a ligar a sessão, como o do administrador (`waha_inboxes_controller.rb:71-73`) |
| **Ligando sem fim** | `STARTING` em duas conferências. É a sessão que perdeu a internet: o motor não a tira desse estado sozinho | Igual a qualquer queda | Sinal | Igual à queda confirmada, menos enquanto alguém está reconectando | Igual à queda confirmada. Reconectar reinicia a sessão |
| **Sessão não existe no motor** | A caixa existe no painel, mas não vem na lista | Nada | Sem sinal | Como hoje | Nada. Contagem no log. Reconectar não resolve esse caso, então o aviso levaria a um botão que falha |
| **Duas caixas na mesma sessão** | Duplicadas de antes do #2478 | Uma linha por caixa. Caem e voltam juntas | Sinal nas duas | Igual nas duas. O membro vê a quem pedir, porque o conector da outra caixa continuaria ligado durante a conferência do número | Um aviso e um lembrete por pessoa, mesmo para quem é membro das duas. Quem é membro de uma só recebe o dela. Na conta de "muitas caíram juntas", valem como uma |

**Regras que valem para todos**
- O aviso só existe se a rotina já viu a caixa conectada. Isso cobre o dia do lançamento sem uma regra especial para a primeira rodada.
- `avisada_em` e `lembrada_em` são gravadas com atualização condicional antes do envio, como em `app/services/whatsapp_hybrid/down_alert.rb:43-52`. Duas rodadas ao mesmo tempo, na troca de versão do painel, não repetem o aviso.
- Conta suspensa e pessoa sem e-mail confirmado não recebem e-mail.
- Caixa de WhatsApp Híbrido não entra: ela já tem o aviso próprio (`WhatsappHybrid::DownAlert`).

## 4. Quem reconecta

Criar a caixa e fazer a primeira conexão continua só de quem já podia. A caixa que já funcionou e caiu pode ser reconectada por qualquer membro dela.

| Pessoa | Na faixa e no e-mail |
|---|---|
| Administrador ou função com gerir caixas | Botão "Reconectar", que abre a aba de conexão da caixa. Nada muda no que pode |
| Quem recebeu a caixa por convite | Botão "Reconectar", que abre a tela dele já na caixa certa. A sessão parada agora religa |
| Outro membro da caixa, com a regra ligada na conta | Botão "Reconectar", na mesma tela |
| Quem vê a caixa sem poder reconectar, ou membro com a regra desligada | "Peça para Carla ou Paulo reconectar." Até dois nomes de administradores. Sem nome disponível: "Peça a um administrador para reconectar." |

**O que o servidor exige do membro** (`InboxPolicy#reconnect_whatsapp?` e `Waha::Conexoes::RegraDoMembro`)
1. Ser membro da caixa. Ver a caixa por `inbox_view` não basta, e `update?` não mudou.
2. A caixa já ter sido vista conectada ou já ter recebido mensagem de cliente.
3. A caixa estar fora. Conectada ou com o motor sem resposta, o pedido é recusado.
4. O número da caixa dar para conferir: ele está no nome da sessão, quem gerencia não conectou outro número de propósito (`Waha::Conexoes::NumeroTrocado`), o conector da caixa está registrado e a sessão não é dividida com outra caixa.
5. Nada além disso: criar, apagar, configurar, trocar o número e desconectar continuam fechados.

**O número é conferido pelo sistema, não pela pessoa.** Na reconexão pelo membro (`Waha::Conexoes::Reconexao`):
1. Primeiro o servidor só religa a sessão. Muitas voltam com o login que já tinham, sem QR Code.
2. Se precisar de QR Code, o servidor registra `conector_desligado_em`, desliga o conector da caixa, confirma e só então mostra o código. Com o conector desligado, nada entra no painel nem sai por ele.
3. Conectou: o servidor compara o número, com e sem o nono dígito. Certo: religa o conector. Diferente: desconecta na hora, e a tela diz qual é o número da caixa.

- `AcompanharReconexaoJob` acompanha a cada 5 segundos, e a rotina de 10 minutos resolve o que sobrar. A caixa não fica esquecida com o conector desligado.
- Um pedido por caixa por vez. O segundo membro acompanha o primeiro. O administrador e o convidado têm precedência e religam o conector antes de seguir.
- Resposta escrita no painel nesse intervalo fica como não enviada, com o motivo e o que fazer (`Waha::Conexoes::EnvioSuspenso`). Reação, "lida" e "digitando" também esperam.
- Reenviar antes de conectar é recusado com o motivo, e a mensagem continua como não enviada. Depois de conectar, o reenvio sai (`Waha::Conexoes::Reenvio`). O conector só lê como reenvio a atualização que traz `external_error`, e o reenvio do Chatwoot apagava essa chave na mesma transação: a mensagem aparecia como enviada sem sair. O conserto vale para toda caixa WAHA.
- Caixa sem conector no motor: o pedido do membro é recusado antes de qualquer mudança, e quem gerencia não fica preso.
- Antes de agir, o servidor confere no motor a configuração da caixa (`Waha::Conexoes::SessaoDaCaixa`, #3349):
  - Membro: o conector registrado na caixa está na sessão dela, aponta para ela e é o único ligado ali. Vale antes até de religar a sessão.
  - Administrador e convidado: só são recusados quando o conector da sessão não é desta caixa nem de outra da mesma conta que divide a sessão, ou quando a sessão é do WhatsApp Híbrido. O motor só aceita um conector por sessão: a caixa antiga usa a sessão com o conector da nova, e as duas continuam reconectando. Sem nenhum conector, segue como antes.
  - Recusado: nada muda no motor, o QR Code não aparece, a tela diz para pedir ajuda, e o log guarda só o id da caixa.
  - Ao apagar a caixa, só sai do motor o que é dela: o conector de outra caixa não conta. Sem resposta do motor, nada é apagado lá.
  - Nas telas, a conferência espera até 3 segundos para conectar e até 3 para o motor responder, e não se repete sozinha (`Waha::Client::LIMITE_DA_TELA`). Passou disso, vale como motor sem resposta, e não como configuração errada. Só a limpeza, que roda em job, fica com o limite comum.
  - A lista da caixa não faz essa conferência: ela só mostra o estado, e cada abertura seria mais uma consulta ao motor.
- Motor sem resposta prende o servidor web por menos tempo, e não uma vez por pessoa (#3388). Toda tela que lê o estado da sessão (conexão do administrador, do convidado e do membro, faixa da lista e aba do WhatsApp Híbrido) espera até 5 segundos para conectar e até 5 pela resposta, sem repetir. Depois da primeira sem resposta, só uma tela pergunta de novo a cada 10 segundos, e as outras recebem "não deu para ver" na hora (`Waha::Conexoes::SemResposta`). Isso vale para o motor inteiro, porque ele mesmo espera no máximo 3 segundos por uma sessão travada. A primeira resposta, ou um pedido de reconexão aceito, volta ao normal. A sessão que não existe (404) não conta como falta de resposta. Sem resposta, a aba do WhatsApp Híbrido não grava nada: "desconectado" pararia o roteamento e viraria aviso de queda. A faixa da lista não consulta com a aba escondida: consulta quando a pessoa volta.
- "Preparando" ou "Conectando" por mais de 90 segundos: a tela diz o que fazer e dá o botão de novo.
- A tela não conseguiu ver o estado (motor sem resposta, ou um estado que o painel não conhece): o botão aparece (#3390). O pedido vai com `only_if_out`, e o servidor confere a sessão antes, com espera de até 5 segundos: conectada ou ligando, nada é pedido; fora, a sessão só reinicia, o que mantém o login que houver; sem resposta, nada é pedido ao motor. Sem login, ela volta com o QR Code. O `logout` fica de fora porque, logo depois de o motor voltar, a caixa boa ainda aparece parada.
- A sessão da caixa não existe mais no motor (404): para quem gerencia, a tela mostra "WhatsApp desconectado", e o botão refaz a sessão pelo mesmo caminho da criação (`Waha::Conexoes::SessaoPerdida`, #3390). A caixa, as conversas e os ids do conector continuam os mesmos, e grupos e proxy seguem as regras da conta. O conector leva sempre o token de um administrador: o dono gravado, se ele ainda administra a conta; senão, quem pediu; senão, o mais antigo. Ele passa a ser o dono gravado. A tela pede com `only_if_out`: se a sessão voltou enquanto isso, o login dela fica. Nada é refeito sem o toque da pessoa. O convidado não refaz: a tela diz para pedir ajuda. Número que também é de outra caixa, desta conta ou de outra: idem, porque o motor só aceita um conector por sessão, e a outra pareceria conectada sem receber nem enviar. A faixa da lista e o aviso de queda continuam sem falar desse caso.
- Mensagem que chega ao celular entre conectar e o conector religar pode não entrar no painel. Nenhuma tela promete o contrário: a de sucesso diz "Confira no celular o que chegou enquanto estava desconectado". A etapa 5 recupera.
- Administrador e convidado com número diferente veem um aviso com os dois números. O sistema não desconecta nada, porque trocar o número é permitido a eles. O botão "Conectar o celular certo" é escolha da pessoa.

**Uma tela só de conexão.** Hoje a tela do convite mostra um carregando sem fim quando a sessão está parada.
Agora as três telas usam a mesma `ConnectionPage.vue`, que recebe em `api` a API do convite ou a do membro. Os estados são os mesmos: verificando, começo, preparando, QR Code, conectando, conectou, venceu, não deu, celular errado, configuração que não confere e motor sem resposta.
- O item do menu do perfil passa a se chamar "Conexão do WhatsApp".
- A tela do convite recebe o número da caixa no endereço. Hoje ela abre sempre a primeira caixa do convite, e quem tem duas pode abrir a errada.
- No celular, a tela avisa que o QR Code não pode ser lido pelo mesmo aparelho.
- "Mostrar outro QR Code" só aparece com o QR Code na tela. Hoje o botão aparece também em "Conectando", e o toque desfaz a conexão (`logout_session`).

**Para onde cada toque leva**

| Toque | Destino |
|---|---|
| "Ver", na lista geral | Lista daquela caixa |
| "Reconectar" ou "Conectar", na faixa e no e-mail | Tela de conexão daquela caixa, com o número dela no endereço |
| Aviso do sino e "Ver a caixa", no e-mail | Lista daquela caixa, onde a faixa tem o botão |
| "Ver as conversas", depois de conectar | Lista daquela caixa |
| "Voltar para as conversas" | Lista daquela caixa |

## 5. O sinal no menu e a faixa na lista geral

No menu que está em produção, as caixas ficam dentro de "Conversas" e depois "Canais", e os dois nascem fechados (`ForkSidebarNav.vue`, #1661). Um sinal só na linha da caixa ficaria escondido. Por isso ele sobe:
- menu aberto: "WhatsApp desconectado" em "Conversas" enquanto está fechado, depois em "Canais", e "Desconectado" na caixa;
- menu recolhido: "!" no ícone de Conversas, e `nomeAcessivel` (`ForkSidebarIcone.vue`) inclui "WhatsApp desconectado";
- celular: "!" no botão que abre o menu, com o nome "Abrir o menu. WhatsApp desconectado" para o leitor de tela.

Na lista geral de conversas entra uma faixa curta por caixa, até duas. Com três ou mais, uma faixa só: "3 caixas estão com o WhatsApp desconectado", com o botão "Ver quais", que abre a lista ali mesmo, com altura limitada, e vira "Mostrar menos". Caixa sem data conhecida de queda não entra: vermelho permanente ensina a ignorar a próxima queda. 

## 6. Textos

| Onde | Texto |
|---|---|
| Menu | WhatsApp desconectado / Desconectado. Quando só há caixas sem data conhecida: WhatsApp não conectado / Não conectado |
| Faixa na caixa | **WhatsApp desconectado** / Desde ontem, às 14h05 / Não dá para receber nem responder clientes por aqui. Até reconectar, responda pelo celular deste WhatsApp. Essas respostas não aparecem no painel. / [Reconectar] ou "Peça para Carla ou Paulo reconectar." |
| Faixa, queda antiga | Desde 12 de novembro, há 3 semanas |
| Faixa, sem data conhecida | **WhatsApp não conectado** / o mesmo texto, com "Até conectar" / [Conectar] |
| Lista geral | **Vendas Centro** / WhatsApp desconectado / [Ver]. Três ou mais: 3 caixas estão com o WhatsApp desconectado / [Ver quais] |
| Sino, aviso | **Vendas Centro:** desconectado desde 2/12, às 14h05. Mensagens de clientes não chegam aqui. |
| Sino, lembrete | **Pós-venda:** continua desconectado, desde 1/12, às 8h40. Mensagens de clientes não chegam aqui. |
| Sino, depois da volta | **Atendimento Loja:** reconectado por Bruno Lima em 30/11, às 10h20. Sem pedido de ninguém: reconectado em 30/11, às 10h20. |
| E-mail, aviso | Assunto e título: O WhatsApp da caixa Vendas Centro desconectou. Corpo: desde quando, o mesmo texto da faixa e como reconectar ou a quem pedir |
| E-mail, lembrete | Assunto e título: O WhatsApp da caixa Vendas Centro continua desconectado. Termina com "Não vamos mandar outro e-mail sobre isso." |
| Tela, começo | **WhatsApp desconectado** / 1. Pegue o celular do número +55 11 90000-0003. 2. Nele, abra o WhatsApp. Toque em ⋮ (Android) ou Configurações (iPhone) e depois em Aparelhos conectados. 3. Toque no botão abaixo e aponte o celular para o QR Code. / [Mostrar o QR Code] / Suas conversas continuam aqui. |
| Tela, só no celular | Este WhatsApp está neste mesmo celular? Ele não consegue ler a própria tela. Entre no painel por um computador ou por outro celular e abra a caixa Vendas Centro. |
| Tela, preparando | **Preparando o QR Code** / Leva alguns segundos. Deixe o WhatsApp do celular aberto em Aparelhos conectados. |
| Tela, venceu | **O QR Code venceu** / O tempo para ler acabou. Deixe o WhatsApp do celular aberto em Aparelhos conectados e toque no botão. / [Mostrar outro QR Code] |
| Tela, não deu | Não deu para mostrar o QR Code agora. Espere um minuto e toque de novo. Se falhar outra vez, toque em Ajuda, no menu. |
| Tela, configuração que não confere | **Não dá para conectar esta caixa por aqui** / O WhatsApp gravado nesta caixa precisa ser conferido pela nossa equipe. Toque em Ajuda, no menu, e diga o nome da caixa: Vendas Centro. / Sem botão, e a tela para de consultar |
| Tela, motor sem resposta | **Não deu para ver a conexão agora** / Estamos tentando de novo sozinhos. Se não mudar em alguns minutos, toque em Ajuda, no menu. / [Mostrar o QR Code] |
| Tela, conectou | **Pronto, o WhatsApp conectou** / As mensagens novas já aparecem aqui. Confira no celular o que chegou enquanto estava desconectado. / [Ver as conversas] |
| Tela, conectando | **Conectando** / Leva alguns segundos. Deixe o WhatsApp do celular aberto. |
| Tela, celular errado (membro) | **O QR Code foi lido pelo celular errado** / Aquele celular não ficou conectado aqui, e o WhatsApp dele continua normal. Pegue o celular do número +55 11 90000-0003 e toque no botão abaixo. / [Mostrar outro QR Code] |
| Tela, outro número (administrador e convidado) | **Este não é o número da caixa** / Conectado agora: +55 11 90000-0099 / Número desta caixa: +55 11 90000-0003 / Foi de propósito? Não precisa fazer nada. Foi sem querer? Pegue o celular do número +55 11 90000-0003 e toque no botão abaixo. / [Conectar o celular certo] |

**Caixa sem data conhecida de queda, na tela de conexão:** o título do começo é "WhatsApp não conectado", e o sucesso diz "As mensagens novas já aparecem aqui. As anteriores continuam no celular."

**O que sustenta as frases**
- "Nem responder por aqui": na caixa WAHA, quem envia é o conector dentro do motor (`app/services/waha/antes_do_envio.rb:1`). Sem conexão, ele não tem por onde enviar. Não testei o que acontece depois com a resposta escrita no painel durante a queda: se sai quando a caixa volta ou se perde. A frase não promete nenhum dos dois.
- "Confira no celular o que chegou": não dizemos que as mensagens do período se perderam. Se a sessão só parou, o WhatsApp pode entregar parte delas, e a etapa 5 vai recuperá-las.

## 7. Decisões tomadas

| Decisão | Resultado |
|---|---|
| Faixa curta também na lista geral de conversas | Sim. É a tela em que a pessoa passa o dia |
| Faixa dentro da conversa aberta | Fora desta etapa |
| Código de números para digitar no WhatsApp, para quem só tem o celular da própria caixa | Issue separada, com teste em celular real |
| "Reconectado" só no sino, sem e-mail novo | Sim |
| E-mail fora da tela de preferências, no máximo dois por queda | Sim |
| Caixa que já estava fora no lançamento | Só o sinal no menu e a faixa dentro dela. Sem faixa na lista geral e sem aviso |
| Membro da caixa reconecta, com o número conferido pelo servidor | Sim, com liberação por conta |

## 8. O que falta provar com celular real

A caixa interna de teste cobre o que os testes automáticos não cobrem. O roteiro está na Issue que liga a regra do membro para todas as contas:
- membro reconecta com o celular certo;
- membro lê com outro celular: a tela avisa, nada entra no painel e o celular é desconectado;
- resposta escrita no painel durante a queda: o que acontece quando a caixa volta;
- aviso no sino e no e-mail ao derrubar a caixa, e o texto da volta com o nome.

## 9. Como voltar atrás

- Reconexão do membro: esvaziar `WAHA_RECONEXAO_DO_MEMBRO_CONTAS`. Um pedido em andamento termina sozinho.
- Tudo: voltar a versão do painel. A tabela nova pode ficar, porque nada da versão anterior a lê. Antes de voltar, conferir se não há linha com `conector_desligado_em` preenchida: essa caixa precisa ser reconectada por um administrador na versão nova.
- Se já saiu algum aviso de queda, apagar na mesma troca as linhas de `notifications` do tipo 16 (`whatsapp_conexao`), e conferir de novo depois que a versão nova parar. A versão anterior não conhece o registro para onde elas apontam, e o sino inteiro da pessoa dá erro. É escrita em produção: pede a aprovação de sempre.
