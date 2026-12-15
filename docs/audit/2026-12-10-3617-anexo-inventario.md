# Anexo do #3617: inventário das customizações do fork tocadas pelo upgrade 4.20.1 → 4.20.3

Data: 10/12/2026. Worktree `feat/3617-upgrade-chatwoot-4203`, HEAD `dd0fb60f93`. Base do fork antes do upgrade:
`a309ec9e5c`. Tags do upstream: `refs/upstream-tags/v4.20.1` e `refs/upstream-tags/v4.20.3`. Complementa
`2026-12-10-3617-upgrade-4203.md` (as decisões ficam lá; aqui fica a conferência arquivo a arquivo).

Só leitura. Nenhum rspec, rails ou bundle rodado (regra do repo: rspec só na CI). Nenhum dado de produção aqui.

## Como foi conferido

Universo: 184 arquivos que o upstream mudou (v4.20.1→v4.20.3) e que o fork já tinha mudado (v4.20.1→`a309ec9e5c`), mais
41 que só o PR mexeu (adaptações nossas). Total: 225.

1. **Patch do fork contra patch novo.** Para cada um dos 184, as linhas `+`/`-` de
   `git diff -U0 v4.20.1 a309ec9e5c -- <arquivo>` (o que o fork fazia sobre o upstream antigo) foram comparadas, como
   multiconjunto e sem espaço das pontas, com as de `git diff -U0 v4.20.3 HEAD -- <arquivo>` (o que o fork faz sobre o
   upstream novo). **125 arquivos têm patch idêntico**: o fork faz exatamente o mesmo sobre a base nova. Os 59 restantes
   foram lidos linha a linha (antes e depois) e estão comentados nas tabelas.
2. **Linhas acrescentadas pelo fork ausentes no HEAD.** A conferência do `preserva.json` foi **refeita dentro da
   worktree** (`/private/tmp/.../scratchpad/inv/preserva_head.json`): o `preserva.json` que estava no scratchpad tinha sido
   gerado com o HEAD do checkout principal (a `main`, que já é o fork) e acusava só 1 arquivo; refeito contra o HEAD da
   worktree dá **158 de 184 com todas as linhas**, como o esperado. Os 26 com falta estão na seção 2.
3. **Linhas que o fork tirou e voltaram.** Linhas que existiam na v4.20.1, que o fork removeu e que estão de novo no HEAD
   (`stats.json`, campo `voltaram`). Foi assim que apareceram os achados 1 e 2.
4. **i18n chave a chave.** JSON do painel e YAML do servidor achatados em `CHAVE.SUB=valor`, nas quatro versões. Para cada
   chave que o fork acrescentou ou mudou: está no HEAD com o mesmo valor? Para cada chave que o fork tirou: voltou? Para
   cada chave nova do upstream: está no HEAD?
5. **Specs.** Para cada spec dos 184: os exemplos (`it`/`describe`/`context`) que o fork acrescentou continuam no HEAD
   (**todos continuam**); os que o fork tirou não voltaram (**nenhum voltou**).
6. **Movidos.** As linhas que sumiram de `webhook_listener.rb`, `attachment.rb`, `inbox.rb`, `search_service.rb`,
   `conversation_finder.rb` e `lib/safe_fetch/request_options.rb` foram procuradas nos módulos novos do `c5f1f65c5b`.

Legenda da coluna "depois": **preservado** = o comportamento do fork está no HEAD (patch idêntico, ou diferença só de
forma/contexto, explicada); **movido para X** = mesmo código, outro arquivo; **mudou** = o comportamento não é mais o de
antes (explicado e julgado na seção 2 e nos ACHADOS).

---

## 1. Tabela por área

### Conversas: lista, ordenação, busca, filtro

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/finders/conversation_finder.rb` | "Não atribuídas" = `awaiting_person` (inclui a que o robô passou, #1377); filtro de funil (#1150); `for_reading` (#1800); fixadas no topo (#3363) | movido: a ordenação com `fixadas:` foi para o método `ConversationFinder#sorted` (`account:` do upstream + `fixadas:`); o resto preservado | `spec/finders/conversation_finder_fixadas_spec.rb`, `conversation_finder_no_funil_spec.rb`, `spec/enterprise/finders/conversation_finder_spec.rb` |
| `app/services/conversations/sort_service.rb` | `apply(scope, sort_by, fixadas: [])`: fixadas primeiro e desempate por id | preservado, assinatura nova `apply(scope, sort_by, account: nil, fixadas: [])`; sem conta ou sem a flag `last_message_sort`, cai na ordem padrão | `spec/services/conversations/sort_service_spec.rb`; leitura linha a linha |
| `app/services/conversations/filter_service.rb` | anúncio de origem escondido (#2271), `for_reading`, datas no fuso da conta (#3151), fixadas | preservado; chamada passa `account: @account, fixadas: fixadas` | `spec/services/conversations/filter_service_spec.rb` (6 exemplos do fork presentes) |
| `app/services/search_service.rb` | busca de conversa restrita ao funil (#1148), sem `mail_subject` (#3119 D19), janela SQL de 3 meses | movido para `app/services/search_service_acesso.rb` (`funnel_visible_conversations`, `restrict_messages_to_funnel`, `readable_conversations` com `for_reading`) e **mudou**: o `OR ... mail_subject ILIKE` voltou na linha 40 (ver ACHADO 1) | `spec/services/search_service/busca_da_lista_spec.rb:500,552` (conversation_view e funil); nada cobre o `mail_subject` |
| `enterprise/app/services/enterprise/search_service.rb` | sem `contact_view` a busca não abre contatos (#1849) | preservado; o filtro por conversa passa a aceitar `conversation_view` além de `conversation_manage` (#1800, #3617) | `spec/enterprise/services/enterprise/search_service_spec.rb` |
| `app/controllers/api/v1/accounts/conversations_controller.rb` | 422 de responsável de outra conta neutralizado; robô (n8n) abrindo = passar para equipe | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/conversations_controller_spec.rb` |
| `app/controllers/api/v1/accounts/companies/conversations_controller.rb` | as 20 mais recentes por `last_activity_at`, sem paginação nem `set_counts` | preservado; ganhou o `MessageSummaryLoader` do upstream (#16825) e o `preload` do robô; `sort_by` continua ignorado | `spec/controllers/api/v1/accounts/conversation_list_message_queries_spec.rb:83`; o exemplo de `companies_controller_spec.rb:10` passa por coincidência (ver ACHADO 3) |
| `app/controllers/api/v1/accounts/contacts/conversations_controller.rb` | ficha do contato por `created_at` e `Contacts::ConversasLegiveis` (#1849) | preservado; só um comentário novo citando o upstream #16825 | `spec/controllers/api/v1/accounts/contacts/conversations_controller_spec.rb` |
| `enterprise/app/controllers/enterprise/api/v1/accounts/conversations_controller.rb` | `contact_inbox` autoriza `create?` antes (quem só lê não começa conversa, #1800); gate de SLA | preservado; só o `private` explícito | `spec/enterprise/controllers/api/v1/accounts/conversations_controller_spec.rb` |
| `app/views/api/v1/conversations/partials/_conversation.json.jbuilder` | veio da IA (#2067), anúncio de origem (#2271), WhatsApp API, contato removido com placeholder | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/conversations_controller_spec.rb` ("placeholder sender") |
| `app/presenters/conversations/event_data_presenter.rb` | chaves do WhatsApp API e convite R3 do card | preservado (patch idêntico) | `spec/presenters/conversations/event_data_presenter_spec.rb`, `_handoff_spec.rb` |
| `app/models/conversation.rb` | concerns do fork (bot handoff, passagem, registro do agente, automação), escopos de trazida | preservado; diferença só no alinhamento da anotação de índices | `spec/models/conversation_spec.rb` (9 exemplos do fork presentes) |
| `app/javascript/dashboard/components/ChatList.vue` | lista nova (#2211), funil, filtros pelo link, Guia | preservado; diferença só na quebra do `import { sortComparator }` | `components/specs/ChatList.spec.js` (adaptado no PR para `getConversationSortOptions`) |
| `app/javascript/dashboard/components/widgets/conversation/ConversationBasicFilter.vue` | trocar a ordem grava o status salvo | preservado (patch idêntico) | `specs/ConversationBasicFilter.spec.js` |
| `app/javascript/dashboard/store/modules/conversations/getters.js` | `conversation_view` só lê; robô não é "minha"; fuso | preservado (patch idêntico) | `store/modules/specs/conversations/getters.spec.js` |
| `app/javascript/dashboard/store/modules/conversations/helpers.js` | filtro por funil e pelo link (#1883) | preservado; só uma linha em branco | `store/modules/specs/conversations/helpers.spec.js` |
| `app/javascript/dashboard/store/modules/conversations/index.js` | janela de mensagens, erro da conversa aberta (#3561), escondidas | preservado (patch idêntico) | `store/modules/specs/conversations/mutations.spec.js` |
| `app/javascript/dashboard/constants/localStorage.js` | chaves `DISMISSED_LABEL_SUGGESTIONS` e `MARCACOES_DO_GRUPO` | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/routes/dashboard/inbox/InboxView.vue` | sem a navegação por contato do upstream | preservado (patch idêntico) | leitura linha a linha |
| `swagger/paths/application/conversation/filter.yml` | sem o parâmetro `timezone` (o fuso é o da conta) | preservado (patch idêntico) | leitura linha a linha |
| `swagger/swagger.json` | mesmo recorte do fork no contrato gerado | preservado (patch idêntico) | leitura linha a linha |

### Funções personalizadas, permissões e caixas

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/policies/inbox_policy.rb` | `inbox_manage`, `inbox_view`, `integration_manage`, `token_manage` no lugar de `administrator?` (#452, #2027) | preservado; `set_whatsapp_callback_permission?` do upstream (#16091) entra pública com `inbox_manage?` (conserto do 558b1def96) | `spec/policies/inbox_policy_spec.rb` |
| `app/controllers/api/v1/accounts/inboxes_controller.rb` | `inbox_view` lista todas; guarda de credencial (#2027); conector | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/inboxes_controller_spec.rb` |
| `app/controllers/api/v1/accounts/callbacks_controller.rb` | Facebook por `inbox_manage`/`integration_manage`, não só admin | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/callbacks_controller_spec.rb` |
| `app/controllers/api/v1/accounts/integrations/shopify_controller.rb` | pedidos só para quem vê o contato | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/integrations/shopify_controller_spec.rb` |
| `app/views/api/v1/models/_hook.json.jbuilder` | configuração do hook visível para `integration_manage` | preservado (patch idêntico) | leitura linha a linha |
| `app/models/account_user.rb` | membro de integração sem ciclo de agente; ausência; conexão do WhatsApp | preservado (patch idêntico) | `spec/models/account_user_spec.rb` |
| `app/helpers/api/v1/inboxes_helper.rb` | `validate_email_channel` aceita o canal já montado | preservado (patch idêntico) | leitura linha a linha |
| `app/models/inbox.rb` | relações do CRM e da API oficial; `InboxDoFork` | movido para `app/models/concerns/inbox_relacoes_do_fork.rb`, incluído no mesmo ponto (ordem do destroy igual); as 5 linhas conferidas | `spec/models/inbox_spec.rb`; leitura linha a linha |
| `app/javascript/dashboard/routes/dashboard/settings/inbox/Settings.vue` | abas do fork, sem `<select>`, credencial por `integration_manage` | preservado (patch idêntico) | `settings/inbox/specs/Settings.spec.js` |
| `app/javascript/dashboard/routes/dashboard/settings/settings.routes.js` | primeira página por função (#452), Pessoas (#1931) | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/api/inboxes.js` | ligar/desligar campanhas da API oficial | preservado (patch idêntico) | `api/specs/inboxes.spec.js` |
| `app/javascript/dashboard/components/widgets/ChannelItem.vue` | `whatsapp_api` na lista de canais | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/components-next/AssignmentPolicy/components/ExclusionRules.vue` | sem estilo de `<select>` nativo | preservado (patch idêntico) | `AssignmentPolicy/components/specs/ExclusionRules.spec.js` |
| `app/javascript/dashboard/routes/dashboard/settings/assignmentPolicy/pages/components/AgentAssignmentPolicyForm.vue` | sem estilo de `<select>` nativo | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/components-next/input/DurationInput.vue` | unidade com `ChoiceSelect` no lugar de `<select>` | preservado: `ChoiceSelect` com `:options="unitOptions"` (agora filtradas pelo prop `units` do upstream), `aria-label` `DURATION_INPUT.UNIT` (existe em en e pt_BR); nenhum `<select>`/`<option>` no arquivo | `input/specs/DurationInput.spec.js` (2 exemplos do fork presentes) |

### WAHA / WhatsApp

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/drops/conversation_drop.rb` | e-mail de aviso mostra só o nome de quem falou no grupo (`Waha::QuemFalouNoGrupo.texto`) | preservado sobre o helper novo do upstream (`render_notification_content`) | `spec/services/waha/quem_falou_no_grupo_spec.rb:131` |
| `app/views/mailers/conversation_reply_mailer/conversation_transcript.html.erb` | transcrição com `QuemFalouNoGrupo.texto` | preservado: com histórico citado usa o corte do upstream (#16775); sem histórico, `QuemFalouNoGrupo.texto` | `spec/services/waha/quem_falou_no_grupo_spec.rb:138` |
| `app/services/message_templates/hook_execution_service.rb` | saudação e fora do horário não vão para grupo (#3332) | preservado (patch idêntico) | `spec/services/message_templates/hook_execution_service_em_grupo_spec.rb` |
| `app/javascript/dashboard/components/widgets/WootWriter/Editor.vue` | marcar pessoas do grupo com @ (#3329/#3355): o evento `toggleUserMention` vale também para a lista do grupo | preservado: `watch(() => isMentionListOpen.value \|\| mostrarPessoas.value)` (o upstream trocou `shouldShowUserMentions` por `isMentionListOpen`, que exige resultado) | `conversa-canal/marcar-no-grupo/specs/campo.spec.js`, `WootWriter/Editor.spec.js` |
| `app/javascript/dashboard/components-next/message/MessageMeta.vue` | hora e "Editada" com a pele do canal, eco do celular | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/routes/dashboard/settings/integrations/Webhooks/WebhookForm.vue` | eventos do card do CRM | preservado (patch idêntico) | leitura linha a linha |
| `app/controllers/api/v1/widget/contacts_controller.rb` | `with_lock` ao apagar atributos | preservado (patch idêntico) | `spec/controllers/api/v1/widget/contacts_controller_spec.rb` |
| `app/actions/contact_identify_action.rb` | `lock!` do contato | preservado (patch idêntico) | `spec/actions/contact_identify_action_spec.rb` |
| `enterprise/app/controllers/api/v1/accounts/whatsapp/access_requests_controller.rb` | pedido de acesso do WhatsApp por `integration_manage` | **mudou: apagado** junto com o upstream (#16809); a rota, o diálogo e a entrada da Automação saíram juntos | `routes/dashboard/settings/inbox/specs/Whatsapp.spec.js` (sem a flag vai para a configuração manual, sem diálogo) |

### Ligações

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `enterprise/app/models/call.rb` | provider `waha`, gravação, cabo por funil | preservado (patch idêntico) | `spec/enterprise/models/call_spec.rb` (5 exemplos do fork presentes) |
| `enterprise/app/finders/call_finder.rb` | preload da gravação, da linha na conversa e da chave da conta (#3508) | preservado; o preload do upstream (`recording_attachment: :blob`) já estava no do fork | `spec/enterprise/finders/call_finder_spec.rb` |
| `enterprise/app/services/whatsapp/call_permission_reply_service.rb` | cabo da permissão só para quem vê a conversa | preservado (patch idêntico) | `spec/enterprise/services/whatsapp/call_permission_reply_service_spec.rb` |
| `app/javascript/dashboard/components-next/call/CallCard.vue` | `eslint-disable` de texto cru | preservado (patch idêntico) | `call/specs/CallCard.spec.js` |
| `app/javascript/dashboard/components-next/call/FloatingCallWidget.vue` | `eslint-disable` de `v-if` na raiz | preservado (patch idêntico) | `call/specs/FloatingCallWidget.spec.js` |
| `app/javascript/dashboard/components-next/message/bubbles/VoiceCall.vue` | quem só lê não liga nem atende (#3165); robô não é "outro agente" | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/composables/useCallSession.js` | toque do WhatsApp dispensado só na aba | preservado (patch idêntico) | `composables/spec/useCallSession.spec.js` |
| `app/javascript/dashboard/composables/useWhatsappCallSession.js` | cabeçalhos do devise por helper do fork | preservado (patch idêntico) | `composables/spec/useWhatsappCallSession.spec.js` |
| `app/javascript/dashboard/routes/dashboard/settings/inbox/settingsPage/WhatsappCallingPage.vue` | `ROUTES_CALLS = false`: sem quem toca, horário e pós-ligação; erro da API nos dois sentidos | preservado; a mensagem de ligação perdida do upstream (#16716) também fica atrás de `ROUTES_CALLS` (o backend só envia com `missed_call_message_enabled === true`) | `settingsPage/specs/WhatsappCallingPage.spec.js` |

### Instagram

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/models/attachment.rb` | mídia do Direct servida da cópia guardada; story com a URL da Meta; chave `conversa_instagram` | movido para `app/models/concerns/attachment_midia_do_instagram.rb` (as 15 linhas conferidas); `file_metadata` chama `instagram_media_urls` | `spec/models/attachment_spec.rb:174,211,222` |
| `app/builders/messages/message_builder.rb` | `params[:private] \|\| false`, documento pelo "+", ficar com a conversa | preservado (patch idêntico) | `spec/builders/messages/message_builder_spec.rb` (7 exemplos do fork presentes) |

### CRM, webhooks e eventos

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/listeners/webhook_listener.rb` | 8 handlers `crm_card_*` e `deliver_crm_webhooks` (payload por webhook, PII opt-in, `CrmDeliveryJob`) | movido para `app/listeners/crm/card_webhook_events.rb` (`include` na linha 2); 36 das 38 linhas iguais; as 2 restantes viraram o método `crm_webhook_payload`, com os mesmos argumentos | leitura linha a linha (não há spec do fan-out; `spec/services/crm/webhooks/emitter_spec.rb` cobre o disparo) |
| `app/models/webhook.rb` | `CORE_WEBHOOK_EVENTS` + `CRM_WEBHOOK_EVENTS` atrás de `Crm::Config.enabled?` | preservado; a lista do core ganhou `article_*` do upstream; ninguém mais lê `ALLOWED_WEBHOOK_EVENTS` | `spec/enterprise/models/webhook_spec.rb` |
| `app/listeners/action_cable_listener.rb` | destinatários por `Crm::Access::Recipients`; recusados `conversation.bot_handoff`, `automatic_assignment` e `broadcast_to_inbox_members` (#3119) | destinatários preservados (`inbox_user_tokens` usa `Crm::Access::Recipients.inbox_members`), `bot_handoff` continua fora; **mudou**: `assignee.changed` leva `automatic_assignment` e o método `broadcast_to_inbox_members` voltou sem uso (ver ACHADO 2) | `spec/listeners/action_cable_listener_spec.rb`, `spec/enterprise/listeners/action_cable_listener_spec.rb` |
| `app/jobs/action_cable_broadcast_job.rb` | anúncio de origem por destinatário; sem metadado `assignment` | preservado (patch idêntico) | `spec/jobs/action_cable_broadcast_job_spec.rb` |
| `lib/events/types.rb` | eventos `crm.card.*`, reunião, Meta Ads, comentários | preservado (patch idêntico) | leitura linha a linha |
| `app/controllers/api/v1/accounts/conversations/messages_controller.rb` | idempotência do CRM, mensagem pelo token do MCP | preservado (patch idêntico) | `spec/controllers/api/v1/accounts/conversations/messages_controller_spec.rb` |
| `app/views/api/v1/accounts/notifications/index.json.jbuilder` | `primary_actor` sem o anúncio para quem não vê (#2271) | preservado; o `available` do upstream é verdadeiro para ator que não é conversa (avisos do Guia, conexão, chave da IA) | `spec/controllers/api/v1/accounts/notifications_controller_spec.rb` ("account AI key notice") |
| `app/javascript/dashboard/components-next/Inbox/InboxCard.vue` | avisos do Guia, da conexão e da chave da IA sem foto; sem o ícone da caixa no da IA (`daIaDaConta`) | preservado: `v-if="isAvailable && inboxIcon && !daIaDaConta"` (o upstream acrescentou `isAvailable`) | `Inbox/specs/InboxCard.spec.js:87-92` |
| `app/services/notification/push_notification_service.rb` | aviso do Guia abre o painel da conta | preservado (patch idêntico) | `spec/services/notification/push_notification_service_spec.rb` |
| `app/models/company.rb` | anotação das colunas novas | preservado (patch idêntico) | leitura linha a linha |
| `app/services/contacts/company_association_service.rb` | sem o "ponte" que cria empresa pelo `company_name` | preservado: a versão nova do upstream (`find_or_create_by_name_or_domain`) também fica fora | `spec/services/contacts/company_association_service_spec.rb` |
| `app/services/data_imports/importer.rb` | sem o prepend de monitores do EE e o merge de contato do fork | preservado (patch idêntico) | `spec/services/data_imports/intercom/importer_spec.rb` |
| `app/models/integrations/hook.rb` | sem checagem da credencial do Google Translate nem do bot exclusivo (#3119 #36/#37); CRM Kanban IA ligado na criação | preservado: o `validate` do Google (agora com `settings_changed_or_enabling?`) continua fora; a validação do Dialogflow e do LeadSquared do upstream entra | `spec/models/integrations/hook_spec.rb`, `spec/enterprise/models/integrations/hook_spec.rb` |
| `app/javascript/dashboard/store/modules/integrations.js` | recarrega as flags da conta depois de ligar integração | preservado (patch idêntico) | `store/modules/specs/integrations/actions.spec.js` |

### Automação, Guia da Plataforma e Central de Ajuda (só PR)

| Arquivo | O que o PR fez | Situação | Prova |
|---|---|---|---|
| `app/services/autonomia/guide/rotas_do_upgrade_fora.rb` | rotas novas sem uso (widget Shopify, `tool_suggestions`, `set_whatsapp_callback_permission`) fora do catálogo | adaptação | `pnpm guia:check` (registrado no doc principal) |
| `app/services/autonomia/guide/formatos/espiao.rb` | segue o `super` quando o método só faz `merge` (8 campos da conta voltam) | adaptação | `formatos_spec` na CI (doc principal) |
| `app/services/autonomia/guide/formatos/construtor.rb` | entradas da conta montadas à mão (`copilot`) | adaptação | idem |
| `lib/operator_guide/formatos-das-acoes.json` | formatos regerados (notificações, conta) | adaptação | idem |
| `lib/operator_guide/formatos-das-acoes-cobertura.md` | relatório refeito pelo `Relatorio` | adaptação | idem |
| `lib/operator_guide/automacao-recursos.yml` | sai `whatsapp/access_requests` | adaptação | `acoes_permitidas_spec` (doc principal) |
| `lib/operator_guide/porques.md` | `_fora_do_guia: copilot_` | adaptação | `pnpm guia:check` |
| `app/javascript/dashboard/helper/guideRouteRegistry.js` | gerado: rotas do Copilot | adaptação (gerado) | `helper/specs/guideRouteRegistry.spec.js` |
| `lib/central_de_ajuda/18/18.02-*.md`, `18.04-*.md` | evidência que o upstream mudou de texto | adaptação | `pnpm central:check` |
| `app/javascript/dashboard/routes/dashboard/settings/inicio/cartoes.js` | Copilot do upstream fora da página de Configurações | adaptação | leitura linha a linha |
| `app/javascript/dashboard/components-next/sidebar/specs/forkSidebarMenu.spec.js` | o menu conhece "Settings Copilot" | adaptação | o próprio spec |

### E-mail

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/javascript/dashboard/components/widgets/conversation/ReplyBox.vue` | e-mail novo, Instagram, ficar com a conversa, voz pela seta, grupo; `copilotAcceptedMessage` como texto | preservado; `copilotAcceptedMessage` vira `{ content, action }` (upstream #16800) também nas assinaturas do fork (`sendMessageAsMultipleMessages(..., decisao)`, `sendMessage(..., decisao)`); `email_quote_appended` do upstream (#16775) entra no `getMessagePayload` e, `false`, no áudio pela seta (`destinoDaVoz`) | `specs/ReplyBox.spec.js` (117 exemplos do fork presentes), `specs/ReplyBoxEmailNovo.spec.js` (`acceptedAction`) |
| `app/presenters/mail_presenter.rb` | DSN sem `Auto-Submitted` é resposta automática (#2600) | preservado (patch idêntico) | `spec/presenters/mail_presenter_spec.rb` |
| `app/controllers/api/v1/accounts/concerns/inbox_credential_guard.rb` (só PR) | `compact_blank`: senha vazia não é senha guardada (teste de SMTP sem login) | adaptação | leitura linha a linha |
| `app/javascript/dashboard/components-next/conversa-canal/email/useIaDoEmail.js` (só PR) | `acceptedAction` na fachada da IA do e-mail | adaptação | `specs/ReplyBoxEmailNovo.spec.js` |
| `.github/scripts/email-protection-eslint.mjs` + `.test.mjs` (só PR) | arquivo compartilhado do widget (CSAT) conferido contra o catálogo do widget | adaptação | o próprio `.test.mjs` |

### Captain / IA / Copilot

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/javascript/dashboard/composables/useCopilotReply.js` | abre o painel direto, fechando o copiloto da Autonom.ia | preservado (patch idêntico); `acceptedAction` do upstream entra | leitura linha a linha |
| `app/javascript/dashboard/components-next/copilot/CopilotLauncher.vue` | sobe quando o painel fixo abre | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/routes/dashboard/settings/captain/Index.vue` | sugestão de etiqueta na lista | preservado (patch idêntico) | leitura linha a linha |
| `config/llm.yml` | `gpt-6.2-sol`; `label_suggestion` mantido | preservado (patch idêntico); o `copilot` do upstream virou `copilot_workflows` | `spec/enterprise/lib/captain/responses_config_spec.rb` |
| `enterprise/app/services/captain/assistant/runner_instrumentation_helper.rb` | ignora mensagens importadas | preservado (patch idêntico) | leitura linha a linha |
| `enterprise/app/services/captain/conversation/agent_message_translation_service.rb` | ignora mensagens importadas | preservado (patch idêntico) | `spec/enterprise/services/captain/conversation/agent_message_translation_service_spec.rb` |
| `app/javascript/dashboard/featureFlags.js` | flags do fork | preservado (patch idêntico) | leitura linha a linha |

### Central de Ajuda (portal)

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/controllers/public/api/v1/portals/articles_controller.rb` | artigo arquivado abre pelo link; sem link de prévia assinado nem troca de idioma (#3120) | preservado; entra só a URL canônica do upstream (#16818). `@is_internal_preview` e `@locale_switch_urls` ficam nil e as views tratam nil | `spec/controllers/public/api/v1/portals/articles_controller_spec.rb` |
| `app/controllers/public/api/v1/portals/categories_controller.rb` | sem troca de idioma | preservado; entra a URL canônica | `spec/controllers/public/api/v1/portals/categories_controller_spec.rb` |
| `app/models/article.rb` | slug sem sufixo aleatório (#3119); portal "plataforma" fora do Copilot | preservado (patch idêntico) | `spec/models/article_spec.rb` |
| `app/models/category.rb` | anotação `icon_color` | preservado (patch idêntico) | leitura linha a linha |
| `app/models/portal.rb` | validação por `json_schema:` | preservado (patch idêntico) | leitura linha a linha |

### Conta, sessão, segurança e infraestrutura

| Arquivo | Comportamento nosso antes | Depois | Prova |
|---|---|---|---|
| `app/models/account.rb` | defaults de provisionamento, flags do fork, `crm_calendar_meetings` | preservado (patch idêntico) | `spec/models/account_spec.rb` |
| `app/models/concerns/account_settings_schema.rb` | `auto_resolve_after` com mínimo 10 | preservado (patch idêntico) | leitura linha a linha |
| `app/models/installation_config.rb` | limpeza de cache por nome | preservado (patch idêntico) | `spec/models/installation_config_spec.rb` |
| `app/models/message.rb` | ficar com a conversa (#2067), assunto do CRM, `json_schema:` | preservado; o PR acrescenta o guarda `history_import` em `set_conversation_activity` (o upstream moveu para `before_commit`) | `spec/models/message_spec.rb` ("keeps the conversation clocks when a history import...") |
| `app/controllers/api/v1/profiles_controller.rb` | ausência (#2737); senha atual não exigida para trocar e-mail (#3124) | preservado (patch idêntico) | `spec/controllers/api/v1/profiles_controller_spec.rb` |
| `app/controllers/devise_overrides/passwords_controller.rb` | sem a volta ao login de MFA depois do reset (#3119) | preservado (patch idêntico) | `spec/requests/devise_overrides/passwords_controller_spec.rb` |
| `enterprise/app/controllers/enterprise/super_admin/app_configs_controller.rb` | `OAUTH_PROVIDER_ENABLED` na lista do internal | preservado; a lista também tem `CHATWOOT_DPA_SIGNING_URL` do upstream | `spec/enterprise/controllers/enterprise/super_admin/app_configs_controller_spec.rb` |
| `config/initializers/rack_attack.rb` | throttles do fork e resposta 429 em envelope `{ error: { code: 'rate_limited' } }` | preservado; o limite de 1.000/min do `conversations/filter` (#16810) e o responder do upstream ficam fora (decisão do Rodrigo) | `spec/requests/rack_attack_throttled_response_spec.rb` |
| `config/initializers/languages.rb` | `LOCALE_PREFERENCE_ALIASES` (`pt` → `pt_BR`) | preservado; croata (`hr`) entra `enabled: false` | leitura linha a linha (sem spec próprio) |
| `app/javascript/dashboard/i18n/index.js` | registro por idioma, sem o glob do upstream | preservado; a linha `hr` do upstream fica fora (coerente com o croata desligado) | `app/javascript/dashboard/i18n/specs/catalogoPorIdioma.spec.js` |
| `config/features.yml` | flags do fork em ext_1/ext_2/ext_3 | preservado; `last_message_sort` do upstream vai para `feature_flags_ext_3` posição 4, desligada | `spec/models/concerns/featurable_positions_spec.rb`, `spec/models/account_spec.rb` |
| `config/application.rb` | `custom/app`, Vigia, MFA desligado com SSO automático | preservado (patch idêntico) | leitura linha a linha |
| `config/installation_config.yml` | marca Autonom.ia | preservado (patch idêntico) | leitura linha a linha |
| `config/routes.rb` | rotas do fork | preservado (patch idêntico); `whatsapp/access_requests` saiu com o upstream | `pnpm guia:check` |
| `db/schema.rb` | ordem de colunas e o índice `vector_idx_knowledge_entries_embedding` | **mudou**: o índice sai pela migration do upstream `20261119073144` (#16731, índice L2 que a busca por cosseno nunca usa); o resto é reordenação | `spec/lib/migrations_seguras/schema_rb_spec.rb`; leitura da migration |
| `lib/safe_fetch/request_options.rb` | limites, proxy, portas, redirecionamentos do fork | movido: o nome decodificado do upstream (#16788) foi para `lib/safe_fetch/download_filename.rb`, sem regex (`[[:cntrl:]]` do upstream casa só Cc; o fork recusa 0–31 e 127–159: equivalente, conferido no Ruby 3.4.13) | `spec/lib/safe_fetch_spec.rb` (22 exemplos do fork presentes + os do upstream) |
| `app/javascript/shared/helpers/MessageFormatter.js` | sem preencher célula vazia de tabela | preservado (patch idêntico) | `shared/helpers/specs/MessageFormatter.spec.js` |
| `app/javascript/dashboard/components/CustomAttribute.vue` | data por helper do fork | preservado (patch idêntico) | `components/specs/CustomAttribute.spec.js` |
| `app/javascript/dashboard/components-next/CustomAttributes/OtherAttribute.vue` | `??` em vez de `\|\|` (0 e falso aparecem) | preservado (patch idêntico) | `CustomAttributes/specs/OtherAttribute.spec.js` |
| `app/javascript/dashboard/components-next/sidebar/Sidebar.vue` | menu do fork | preservado (patch idêntico) | `sidebar/specs/Sidebar.spec.js`, `forkSidebarMenu.spec.js` |
| `app/javascript/dashboard/routes/dashboard/dashboard.routes.js` | rotas do fork | preservado (patch idêntico) | leitura linha a linha |
| `app/javascript/dashboard/components/widgets/conversation/EmptyState/EmptyState.vue` | tela inicial (#1801) | preservado (patch idêntico) | leitura linha a linha |
| `tailwind.config.js` | `public_booking` e animação `segment-select` | preservado (patch idêntico) | leitura linha a linha |
| `package.json` | scripts do fork (`guia:*`, `central:*` etc.) | preservado (patch idêntico) | leitura linha a linha |
| `Gemfile.lock` | gems do fork | preservado (patch idêntico: as 108 linhas do fork iguais; só as versões do upstream mudam) | leitura do diff |
| `pnpm-lock.yaml` | pacotes do fork | preservado (patch idêntico) | leitura do diff |
| `.github/workflows/run_foss_spec.yml` | apagado (o fork tem CI própria) | preservado: continua apagado | `git show HEAD:` falha |
| `config/initializers/message_verifiers_legacy.rb` (só PR) | assinaturas antigas (Marshal) lidas pelo leitor seguro em todo verificador do fork | adaptação | `spec/config/message_verifiers_legacy_spec.rb` |
| `lib/redis/secure_storage.rb` (só PR) | grava JSON, lê o antigo pelo leitor seguro | adaptação | `spec/lib/redis/secure_storage_spec.rb` |

### Módulos novos do `c5f1f65c5b` (só PR)

| Arquivo | Conteúdo | Conferência |
|---|---|---|
| `app/listeners/crm/card_webhook_events.rb` | handlers `crm_card_*` e entrega | igual ao bloco antigo do `WebhookListener` (ver CRM) |
| `app/models/concerns/attachment_midia_do_instagram.rb` | mídia do Instagram | 15/15 linhas |
| `app/models/concerns/inbox_relacoes_do_fork.rb` | relações do CRM e da API oficial | 5/5 linhas, mesmo ponto de inclusão |
| `app/services/search_service_acesso.rb` | funil e leitura na busca | ver busca e ACHADO 1 |
| `lib/safe_fetch/download_filename.rb` | nome decodificado sem regex | ver infraestrutura |

### Specs (dos 184: 41 specs Ruby e 8 JS; mais os do PR)

Para todas: os exemplos que o fork acrescentou continuam no HEAD e os que o fork tirou não voltaram (seção "Como foi
conferido", item 5).

| Arquivo | O que o fork fazia | Depois |
|---|---|---|
| `spec/builders/messages/instagram/message_builder_spec.rb` | tira exemplos do Unified Login; caixa sem saudação | preservado (patch idêntico) |
| `spec/builders/messages/message_builder_spec.rb` | documento pelo "+" (#1702) | preservado |
| `spec/controllers/api/v1/accounts/articles_controller_spec.rb` | sem prévia e sem noindex (#3120) | preservado; o teste de rascunho de 50.000 caracteres do upstream também fica fora (o arquivo é o da `main`) |
| `spec/controllers/api/v1/accounts/callbacks_controller_spec.rb` | agente sem `inbox_manage` não conecta Facebook | preservado |
| `spec/controllers/api/v1/accounts/companies_controller_spec.rb` | metadado de cidade e anotação nula | preservado; ver ACHADO 3 sobre o exemplo do upstream |
| `spec/controllers/api/v1/accounts/conversations_controller_spec.rb` | placeholder "Contato removido"; sem o 422 | preservado |
| `spec/controllers/api/v1/accounts/conversations/messages_controller_spec.rb` | retry zera `content_attributes` | preservado |
| `spec/controllers/api/v1/accounts/inboxes_controller_spec.rb` | caixa sem app secret continua sendo criada | preservado |
| `spec/controllers/api/v1/accounts/integrations/shopify_controller_spec.rb` | agente não conecta | preservado |
| `spec/controllers/api/v1/accounts/macros_controller_spec.rb` | 2 exemplos em quarentena | preservado |
| `spec/controllers/api/v1/accounts/notifications_controller_spec.rb` | aviso da chave da IA | preservado |
| `spec/controllers/api/v1/accounts/portals_controller_spec.rb` | admin não cria portal | preservado (arquivo = `main`) |
| `spec/controllers/api/v1/profiles_controller_spec.rb` | e-mail sem senha atual | preservado |
| `spec/controllers/public/api/v1/inbox/conversations_controller_spec.rb` | conversa com muitas mensagens sem N+1 (#3595) | preservado; `consultas(&)` só por estilo |
| `spec/controllers/public/api/v1/portals_controller_spec.rb` | logo no idioma padrão | preservado |
| `spec/controllers/public/api/v1/portals/articles_controller_spec.rb` | fixtures por idioma, sem prévia | preservado; entram os exemplos da URL canônica |
| `spec/controllers/public/api/v1/portals/categories_controller_spec.rb` | sem troca de idioma | preservado (arquivo = `main`) |
| `spec/controllers/widgets_controller_spec.rb` | sem o exemplo de robô de busca | preservado |
| `spec/enterprise/controllers/enterprise/super_admin/app_configs_controller_spec.rb` | redirect para as configurações | preservado; o exemplo novo do upstream adaptado igual |
| `spec/enterprise/lib/captain/responses_config_spec.rb` | `gpt-6.2-sol` | preservado com a feature renomeada `copilot_workflows` |
| `spec/enterprise/models/call_spec.rb` | ligação WAHA | preservado |
| `spec/enterprise/models/conversation_spec.rb` | Captain não limpa ao reabrir | preservado |
| `spec/enterprise/services/captain/assistant/agent_runner_service_spec.rb` | chaves internas fora do contato | preservado |
| `spec/enterprise/services/captain/conversation/agent_message_translation_service_spec.rb` | `translation_provider: 'captain'` | preservado |
| `spec/enterprise/services/voice/call_transcription_service_spec.rb` | `reindex` sem searchkick | preservado |
| `spec/initializers/rack_attack_spec.rb` | apagado | preservado: continua apagado |
| `spec/lib/safe_fetch_spec.rb` | 22 exemplos do fork | preservado |
| `spec/listeners/action_cable_listener_spec.rb` | sem o exemplo do `bot_handoff` | preservado |
| `spec/listeners/webhook_listener_spec.rb` | WAHA status em quarentena | preservado |
| `spec/mailboxes/imap/imap_mailbox_spec.rb` | fluxo IMAP do fork, DSN | preservado |
| `spec/mailboxes/reply_mailbox_spec.rb` | `in_reply_to` da conta inteira | preservado |
| `spec/mailers/conversation_reply_mailer_spec.rb` | CSAT com a marcação do fork | preservado |
| `spec/models/account_spec.rb` | mapa das flags | preservado; ext_3 ganha `feature_last_message_sort: 8` |
| `spec/models/account_user_spec.rb` | tokens OAuth por conta | preservado |
| `spec/models/conversation_spec.rb` | trazida, auto-resolve | preservado |
| `spec/models/inbox_spec.rb` | portal da caixa | preservado |
| `spec/models/integrations/hook_spec.rb` | sem os exemplos do Google | preservado; os exemplos novos do Google também ficam fora |
| `spec/models/message_spec.rb` | revogável, reabrir | preservado; + exemplo do `history_import` |
| `spec/presenters/mail_presenter_spec.rb` | DSN | preservado |
| `spec/services/conversations/filter_service_spec.rb` | fuso da conta | preservado |
| `spec/services/data_imports/intercom/importer_spec.rb` | sem "lead" | preservado |
| `app/javascript/dashboard/components-next/Inbox/specs/InboxCard.spec.js` | avisos da conexão e da IA | preservado |
| `app/javascript/dashboard/components-next/input/specs/DurationInput.spec.js` | unidade pela lista de escolha | preservado |
| `app/javascript/dashboard/components/widgets/conversation/specs/ReplyBox.spec.js` | 117 exemplos do fork; mocks simplificados de assinatura e UI settings | preservado; os mocks voltaram a ser os parametrizados do upstream (`uiSettings`, `signature`) porque o `mountEmail` do fork passou a usar `channel_email_quoted_reply_enabled`; o `import { ANOTAR_LIGACAO }` está na linha 17 |
| `app/javascript/dashboard/components/widgets/WootWriter/Editor.spec.js` | sem os exemplos de IME | preservado |
| `app/javascript/dashboard/routes/dashboard/settings/inbox/settingsPage/specs/WhatsappCallingPage.spec.js` | sem roteamento, horário e pós-ligação | preservado; exemplos novos do upstream dessas áreas também fora |
| `app/javascript/dashboard/store/modules/specs/conversations/getters.spec.js` | robô não é "minha" | preservado |
| `app/javascript/dashboard/store/modules/specs/conversations/mutations.spec.js` | dica da API oficial | preservado |
| `app/javascript/dashboard/store/modules/specs/integrations/actions.spec.js` | recarregar a conta | preservado |
| Só PR: `spec/config/message_verifiers_legacy_spec.rb`, `spec/lib/redis/secure_storage_spec.rb`, `spec/models/concerns/featurable_positions_spec.rb`, `spec/services/campaign_journey/sent_message_recorder_enviado_spec.rb` (chave em texto no JSON), `spec/services/crm/follow_ups/due_processor_internal_meeting_spec.rb` (endpoint FCM), `spec/services/relationships/value_patch_internal_writers_spec.rb` (`contact_inbox` do #16689), `components/specs/ChatList.spec.js`, `specs/ReplyBoxEmailNovo.spec.js`, `sidebar/specs/forkSidebarMenu.spec.js` | adaptações ao upstream | conferidos no diff `a309ec9e5c..HEAD` |
| Só PR: `tests/qa/instagram-testers/{server,evidence,evidence.test}.mjs` | plugin YAML na QA do Instagram | adaptação |

### i18n (uma linha por arquivo)

Conferido chave a chave (item 4). "fork +A ~M" = chaves que o fork acrescentou / mudou de valor sobre a v4.20.1; "ok" =
quantas estão no HEAD com o mesmo valor; "up +N" = chaves novas da v4.20.3, todas presentes no HEAD.

| Arquivo | Resultado |
|---|---|
| `en/conversation.json` | fork +24 ~7, ok 31/31; 18 que o fork tirou seguem fora; up +5 presentes |
| `en/inbox.json` | fork +6, ok 6/6; up +1 |
| `en/inboxMgmt.json` | fork +406 ~3, ok 409/409; up +33 |
| `en/integrations.json` | fork +31 ~2, ok 33/33; up +27 |
| `en/settings.json` | fork +74 ~1, ok 75/75; up +53 (diferença de patch só na vírgula de `COPILOT`) |
| `hr/campaign.json` | fork +100, ok 100/100 (croata desligado) |
| `zh_CN/campaign.json` | fork +100, ok 100/100 |
| `pt_BR/advancedFilters.json` | fork +1, ok; up +1 |
| `pt_BR/components.json` | fork +1 ~10, ok 11/11 (inclui `DURATION_INPUT.UNIT`) |
| `pt_BR/contact.json` | fork +45 ~1, ok 46/46 (importar/exportar contatos restaurados); up +2 |
| `pt_BR/conversation.json` | fork +41 ~16, ok 57/57 ("Mensagem(ns)" restaurado); up +17 traduzidas |
| `pt_BR/generalSettings.json` | fork +7 ~2, ok 9/9; up +77 |
| `pt_BR/helpCenter.json` | fork +101 ~3, ok 104/104; up +30 ("SEO" igual ao en, termo técnico) |
| `pt_BR/inboxMgmt.json` | fork +429 ~53, **ok 477/482**: as 5 que faltam são `ADD.WHATSAPP.EMBEDDED_SIGNUP.ACCESS_REQUEST.{DESCRIPTION, FORM_DESCRIPTION, USE_CASE_LABEL, USE_CASE_PLACEHOLDER, ERROR}`, do pedido de acesso que o upstream removeu (#16809); nenhum código lê essas chaves no HEAD; `TABS.VOICE` restaurado; up +151 |
| `pt_BR/integrations.json` | fork +31 ~78, ok 109/109 (diferença de patch só em vírgulas e ordem); up +259 |
| `pt_BR/report.json` | fork +4, ok 4/4; a chave que o fork tirou segue fora; up +11 |
| `pt_BR/settings.json` | fork +79 ~39, ok 118/118; up +84 (`COPILOT` = "Copiloto") |
| `pt_BR/sla.json` | fork +1, ok; up +4 |
| `pt/components.json`, `pt/inboxMgmt.json`, `pt/settings.json` | fork ok 1/1, 7/7, 88/88 |
| `config/locales/en.yml` | fork +1125 ~2, ok 1127/1127; up +16 |
| `config/locales/pt_BR.yml` | fork +1110 ~28, ok 1137/1138: a que falta é `super_admin.captain_model_overrides.features.copilot`, que o upstream renomeou para `copilot_workflows` (no HEAD = "Copiloto"); up +115 (`conversations.activity.via_copilot` segue "via Copilot", nome próprio) |
| `config/locales/pt.yml` | fork +1, ok; up +115 |
| Pacotes de seguros (só PR): `pacotes/seguros/{corretora,saude_beneficios}/{en,pt_BR}.json` | sai `ACCESS_REQUEST.USE_CASE_PLACEHOLDER` com o pedido de acesso |
| `scripts/i18n-pacotes/fora-do-pacote.json` (só PR) | textos de ligação perdida declarados fora do pacote |

---

## 2. Os 26 arquivos com linhas do fork ausentes no HEAD

| Arquivo | Linhas | O que aconteceu |
|---|---|---|
| `app/listeners/webhook_listener.rb` | 38 | movidas para `Crm::CardWebhookEvents` (36 iguais; as 2 do `PayloadBuilder.new(` / `CrmDeliveryJob.perform_later(` viraram `crm_webhook_payload`, mesmos argumentos). Continua |
| `app/models/attachment.rb` | 15 | movidas para `AttachmentMidiaDoInstagram` (15/15). Continua |
| `app/models/inbox.rb` | 5 | movidas para `InboxRelacoesDoFork` (5/5), no mesmo ponto. Continua |
| `app/services/search_service.rb` | 8 | 3 movidas para `SearchServiceAcesso` (`funnel_scope`); as outras 5 foram reescritas sobre o `accessible_conversations` do upstream: funil continua (conversas e mensagens), janela de 3 meses continua (`messages.created_at`). **Mudou** só o `mail_subject` (ACHADO 1) |
| `app/finders/conversation_finder.rb` | 1 | a chamada com `fixadas:` está em `ConversationFinder#sorted`. Continua |
| `app/listeners/action_cable_listener.rb` | 6 | destinatários continuam por `Crm::Access::Recipients` (em `inbox_user_tokens`, linha 196) e `VeioDaIa` no `assignee.changed` (linha 94). Mudou o metadado (ACHADO 2) |
| `app/javascript/dashboard/components-next/input/DurationInput.vue` | 5 | `unitChoices` virou `unitOptions` (o upstream passou a montar as opções pelo prop `units`); continua `ChoiceSelect`, **nenhum `<select>` nativo voltou** |
| `app/javascript/dashboard/i18n/locale/pt_BR/inboxMgmt.json` | 5 | textos do pedido de acesso do WhatsApp; o upstream removeu a função (#16809). Comportamento do fork **não existe mais**: decisão registrada no doc principal |
| `app/controllers/api/v1/accounts/companies/conversations_controller.rb` | 2 | o comentário ganhou a menção ao #16825 e a variável virou local para passar pelo `MessageSummaryLoader`. As 20 mais recentes, sem paginação, continuam (linhas 5–10) |
| `app/javascript/dashboard/components/widgets/conversation/ReplyBox.vue` | 2 | `copilotAcceptedMessage = ''` virou `= null` (objeto `{ content, action }` do upstream #16800); a métrica lê `?.content`. Continua, com `decisao` do fork |
| `app/javascript/dashboard/components/widgets/conversation/specs/ReplyBox.spec.js` | 2 | mocks fixos `getMessageSignature: () => ''` / `getUISettings: () => ({})` trocados pelos parametrizados; exemplos do fork todos presentes |
| `spec/models/account_spec.rb` | 2 | comentário e mapa da ext_3 reescritos com `feature_last_message_sort: 8`; as três flags do fork continuam |
| `app/drops/conversation_drop.rb` | 1 | `Waha::QuemFalouNoGrupo.texto` continua, agora dentro do `render_notification_content` do upstream |
| `app/views/mailers/conversation_reply_mailer/conversation_transcript.html.erb` | 1 | continua: `QuemFalouNoGrupo.texto` quando não há histórico citado |
| `app/javascript/dashboard/components-next/Inbox/InboxCard.vue` | 1 | `!daIaDaConta` continua, junto com o `isAvailable` do upstream |
| `app/javascript/dashboard/components/widgets/WootWriter/Editor.vue` | 1 | `mostrarPessoas` continua no watch do `toggleUserMention` (agora com `isMentionListOpen`) |
| `app/javascript/dashboard/i18n/locale/pt_BR/integrations.json` | 1 | só vírgula/ordem; a chave `HEADER` = "Catálogo de Ferramentas" está no HEAD |
| `app/models/webhook.rb` | 1 | a última linha da lista ganhou `article_*` do upstream; `CORE` + `CRM` continuam |
| `app/services/conversations/filter_service.rb` | 1 | `fixadas:` continua, com `account:` |
| `app/services/conversations/sort_service.rb` | 1 | assinatura `fixadas:` continua, com `account: nil` |
| `config/locales/pt_BR.yml` | 1 | `copilot` → `copilot_workflows` (renomeado pelo upstream), valor "Copiloto" |
| `db/schema.rb` | 1 | índice vetorial apagado pela migration do upstream #16731 (o fork não tinha decisão sobre ele) |
| `enterprise/app/controllers/api/v1/accounts/whatsapp/access_requests_controller.rb` | 1 (apagado) | o controller saiu com o upstream; o gate `integration_manage` do fork não tem mais onde valer |
| `enterprise/app/controllers/enterprise/super_admin/app_configs_controller.rb` | 1 | quebra de linha: `OAUTH_PROVIDER_ENABLED` continua, `CHATWOOT_DPA_SIGNING_URL` entra |
| `spec/controllers/public/api/v1/inbox/conversations_controller_spec.rb` | 2 | `consultas(&)` no lugar de `{ yield }` (estilo do rubocop novo); mesmo teste |
| `spec/enterprise/lib/captain/responses_config_spec.rb` | 1 | `feature: 'copilot'` → `'copilot_workflows'`, mesmo modelo `gpt-6.2-sol` |

---

## 3. ACHADOS (regressão real ou dúvida)

> **Resolução (10/12, mesma rodada):** os três foram tratados no PR. ACHADO 1: a linha do `mail_subject` saiu e o spec do D19 existe. ACHADO 2: saíram `automatic_assignment` (OSS e EE) e `broadcast_to_inbox_members`. ACHADO 3: o exemplo foi trocado por um spec que trava as 20 mais recentes. As tabelas abaixo descrevem o estado ANTES desses consertos.

1. **A busca de conversas voltou a procurar no assunto do e-mail, contra a neutralização do #3119.**
   `app/services/search_service.rb:40` (`OR conversations.additional_attributes->>'mail_subject' ILIKE :search`).
   O #3119 recusou isso (`docs/audit/2026-11-22-3119-neutralizacoes.md:26`; inventário D19: "recusar o `OR ... mail_subject`
   na busca"). Na `a309ec9e5c` a linha não existia; no HEAD voltou, porque o upstream reescreveu `filter_conversations` em
   cima do `accessible_conversations` e a resolução do conflito pegou a versão dele. Nenhum spec pega: o D19 prometia
   "busca de conversa pelo assunto de e-mail não encontra conversa sem outro casamento", mas
   `spec/services/search_service_spec.rb:281` só tem o comentário. Cenário: na página de busca (aba Conversas, `search_type:
   'Conversation'`), procurar "orçamento" passa a trazer conversas de e-mail cujo assunto tem "orçamento" sem outro casamento.
   Pesa a favor de aceitar: a busca da lista do fork (`SearchService::BuscaDaLista`, #2211) já procura no assunto
   (`busca_da_lista_spec.rb:394`). **Decisão do Rodrigo**: (a) tirar a linha e escrever o spec que o D19 pedia; ou (b)
   aceitar e registrar no doc principal que a neutralização caiu. Recomendação: (b), porque a lista já faz isso e as duas
   buscas ficam coerentes; mas não pode ficar sem registro.

2. **`assignee.changed` voltou a levar `automatic_assignment`, e `broadcast_to_inbox_members` voltou sem uso.**
   `app/listeners/action_cable_listener.rb:95` e `:144`. O #3119 recusou os dois (`2026-11-22-3119-neutralizacoes.md:10`), e
   `app/jobs/action_cable_broadcast_job.rb:42` ainda diz "refused with automatic_assignment". O motivo da recusa do helper
   (usar `inbox.members`) não vale mais: agora ele passa por `inbox_user_tokens` → `Crm::Access::Recipients`. Efeito hoje:
   nenhum, porque nada no painel lê `automatic_assignment` (grep em `app/javascript` sem resultado) e o método não é chamado
   por ninguém (`git grep broadcast_to_inbox_members` só acha a definição). Não é regressão de comportamento; é decisão
   revertida sem registro mais código morto (regra do repo: remover). Conserto pequeno: tirar o `merge(automatic_assignment:)`
   e o método, ou registrar a aceitação e atualizar o comentário do job.

3. **Prova falsa na lista de conversas da empresa.** `spec/controllers/api/v1/accounts/companies_controller_spec.rb:10`
   (exemplo do upstream, "applies last message ordering within the company") passa por coincidência: o endpoint do fork
   ignora `sort_by` e ordena por `last_activity_at desc` com `limit(20)`, e a conversa com mensagem também é a de atividade
   mais recente. Não há regressão (o comportamento do fork, 20 mais recentes sem página, está em
   `companies/conversations_controller.rb:5-10`), mas o exemplo afirma algo que o código não faz e nenhum spec trava as
   "20 mais recentes sem paginação". Sugestão: trocar o exemplo por um que trave o comportamento do fork.

Nota de processo (não é achado de código): o `preserva.json` do scratchpad não deve ser usado como prova. Ele foi gerado
com o HEAD do checkout principal e acusava só 1 arquivo; o refeito dentro da worktree acusa 26 (seção 2).

## 4. Conferido e ok

- 173 dos 184 arquivos do upstream preservados, 125 deles com patch do fork idêntico sobre a v4.20.3.
- 5 movidos para os módulos novos do `c5f1f65c5b`, com as linhas encontradas lá: `webhook_listener.rb`, `attachment.rb`,
  `inbox.rb`, `conversation_finder.rb` (`#sorted`), `request_options.rb` (`DownloadFilename`).
- 6 mudaram: `search_service.rb` (achado 1), `action_cable_listener.rb` (achado 2), `pt_BR/inboxMgmt.json` e
  `access_requests_controller.rb` (pedido de acesso removido pelo upstream, decisão registrada), `db/schema.rb` (índice
  vetorial sem uso removido pelo upstream), `pt_BR.yml` (chave `copilot` renomeada pelo upstream, valor mantido).
- Nenhum `<select>` nativo voltou (`DurationInput.vue`, `ExclusionRules.vue`, `AgentAssignmentPolicyForm.vue`).
- Todos os exemplos de spec que o fork acrescentou estão no HEAD; nenhum exemplo que o fork tirou voltou.
- i18n: nenhuma chave do fork perdida além das 5 do pedido de acesso e da `copilot` renomeada; todas as chaves novas do
  upstream estão no pt_BR.
- Os 41 arquivos só do PR são adaptações coerentes com as decisões do doc principal.
