# Liberação de funcionalidade por conta

Funcionalidade atrás de flag tende a ficar ligada só na conta piloto: entra, é testada numa conta e ninguém volta para
liberar nas outras. Este documento é o catálogo das flags (de quem é cada uma e se pode ser ligada) e o registro do
que está em piloto. A regra de processo está em [processo-de-release.md](processo-de-release.md#pedido-de-vaga):
todo PR declara a "Liberação" e a Orquestração confere em produção depois do deploy.

## Como conferir

```sh
ruby .github/scripts/feature_flags_por_conta.rb [flag ...] > "$TMPDIR/flags.sql"   # Ruby do projeto (rbenv)
```

O SQL abre `BEGIN READ ONLY`, conta as contas ativas (`status = 0`) com cada flag e lista os IDs. Roda pelo `psql`
dentro do `chatwoot-web` via SSM, nas duas stacks (comandos em [prospeccao_e0_rollout_rollback.md](prospeccao_e0_rollout_rollback.md)).
Nunca por `rails runner`.

De onde vem o estado de uma conta nova (`before_create`):

- `Featurable#enable_default_features` liga o que estiver `enabled` no `ACCOUNT_LEVEL_FEATURE_DEFAULTS`
  (InstallationConfig), que segue o `enabled` do `config/features.yml` só para itens novos: o ConfigLoader do deploy
  não sobrescreve o valor já gravado. Mudar o padrão de uma flag existente é por migration com
  `FeatureFlagRollout.padrao!` (`lib/feature_flag_rollout.rb`).
- `Autonomia::AccountProvisioningDefaults` depois põe na coluna `feature_flags` um número fixo como base
  (`AUTONOMIA_DEFAULT_ACCOUNT_FEATURE_FLAGS`, padrão `8950126033336532983`) e **religa por cima os padrões por nome**
  do `ACCOUNT_LEVEL_FEATURE_DEFAULTS`, menos as `chatwoot_internal` (#1175). Não toca na `feature_flags_ext_1`.
  Antes do #1175 o número apagava tudo o que o padrão por nome tinha ligado nessa coluna (era o caso do `companies`).
- Desde o #1175 (migration `20261025100000`) a conta nova nasce com as que, segundo a Orquestração em 13/10/2026,
  já estão ligadas em todas as contas: `data_import`,
  `delayed_automations`, Relacionamentos (as três), `meta_ads_hub`, `email_template_import`,
  `whatsapp_templates_journey`, `crm_configurar_caixas` e `companies`, além de `campaign_open_window_text`
  (`20261024100001`) e das que já eram padrão. Antes, a conta 23 do autonomia (criada em 08/10) nasceu com o Instagram
  assistido e sem Relacionamentos nem Anúncios da Meta.
- Desde a migration `20261223141900` a conta nova nasce também com as 48 funções liberadas para todas as contas em
  23/12/2026 (a lista está na migration). As contas que já existiam foram ligadas pela Orquestração. Continuam
  desligadas, por ainda não estarem prontas: `agente_seguro_garantia_akad`, `last_message_sort`, `captain_classifier` e
  `conversation_monitors`.
- Desde a migration `20261223180646` a conta nova nasce com `agente_sabe_quem_fala` (#4009, "Pessoa próxima"), liberada
  para todas as contas em 23/12/2026. As que já existiam são ligadas pela Orquestração.
- Desde a migration `20261223183651` a conta nova nasce com `agente_conhece_seguro` (#4066), decisão do Rodrigo em 23/12/2026
  para todas as contas do nicho seguros. Ela só mostra, em cada agente, a opção "Responder sobre o seguro do cliente", que nasce
  desligada: nenhum atendimento muda até a corretora ligar. Fora do nicho não faz nada. As contas que já existiam são ligadas pela
  Orquestração.
- Desde a migration `20261225093000` a conta nova nasce com `meta_ads_venda_na_conversa` (#4010, "Vender na conversa"), liberada para
  todas as contas em 25/12/2026. Nada é vendido até a dona escrever num post o que vende. As contas que já existiam são ligadas
  pela Orquestração.
- Desde a migration `20261225095925` a conta nova nasce com `agente_sabe_de_onde_veio` (#4010 e #4012), liberada para todas as contas em
  25/12/2026: o agente recebe o anúncio ou o post que trouxe a pessoa. As contas que já existiam são ligadas pela Orquestração.
- Super Admin → liga e desliga por conta.
- Lista de contas por variável de ambiente (`INSTAGRAM_TESTER_ALLOWED_ACCOUNT_IDS` e afins) → não aparece no SQL;
  conferir a variável.

## Catálogo

### Nossas (criadas pelo fork)

| Flag | Origem |
|---|---|
| `relationships_attributes`, `relationships_company_media`, `relationships_navigation` | #760 (Relacionamentos) |
| `instagram_assisted_onboarding` | Instagram assistido (#995). Aposentada em 13/12/2026 (#3860): fora do Super Admin, desligada para conta nova; o desligamento nas contas é por SQL |
| `meta_ads_hub` | Anúncios da Meta (#1100) |
| `email_template_import` | Importar modelo de e-mail (#1099) |
| `crm_booking_v2` | Agendamento WhatsApp-first (#1187): página de agendamento sem Google/Microsoft, link por cliente, avisos no WhatsApp, Resultados, IA marcando horário e "+ Novo › Reunião" pela agenda (#1265). Também exige `CRM_CALENDAR_MEETINGS_ENABLED=true` na stack (ligado nas duas). Desligada = página e gaveta antigas, sem deploy |
| `customer_base` | Base de clientes (#1240): leitura nova da planilha na importação de contatos, em Públicos e em "Trazer minha lista" (#1246). **Virou o padrão no #3861 (13/12/2026)**: a migration `20261213113907` a ligou em todas as contas e nas novas, e a entrada do `features.yml` ficou `hidden` (some do Super Admin e não é desligada quando alguém salva a conta lá; o bit `1 << 15` da `feature_flags_ext_1` fica). O código ainda lê a flag até o PR que apaga a leitura antiga. Voltar: o `down` da migration desliga só as contas que ela ligou; nas duas stacks a Orquestração já tinha ligado todas por psql em 13/12 (backup em `docs/orquestracao/backups/customer-base-*`, local), então lá o `down` só volta o padrão de conta nova e as contas voltam pelo backup |
| `whatsapp_templates_journey` | Modelos do WhatsApp (#1320/#1330): criar, editar, apagar, duplicar e subir mídia de modelos na Meta pela API nova. Desligada = essas escritas respondem 404 sem chamar a Meta; listar e "onde está em uso" seguem abertos. Bit 16 da `feature_flags_ext_1` |
| `crm_configurar_caixas` | Caixas no CRM (#1149): a tela CRM → Caixas no CRM no lugar da gaveta Configurar caixas — o que chega em cada caixa, quem cuida de quê e o que o sistema faz sozinho — e a API `crm/caixas`. Desligada = gaveta antiga e a API responde 404. Antes de ligar numa conta grande, repetir o EXPLAIN da lista restrita na maior conta. Bit 17 da `feature_flags_ext_1` |
| `campaign_open_window_text` | Conversa aberta na campanha (#1335): na campanha do WhatsApp oficial, quem falou com a caixa nas últimas 24 h recebe uma mensagem escrita (sem modelo), com a ajuda para escrever; a janela é conferida de novo em cada envio e o 131047 cai para o modelo. Ligada em todas as contas e nas novas (migration `20261024100001`). Desligada = modelo para todos e a API `campaign_journey/conversa_aberta` responde 404. Bit 18 da `feature_flags_ext_1` |
| `followup_template_real_values` | Follow-up de IA com dados reais (#1336): fora das 24 h, a variável do modelo que o perfil liga ao catálogo (`negocio.valor`, `negocio.prazo`, `negocio.responsavel`, `cliente.*`…) vai com o dado do card, no follow-up e no retorno agendado; modelo cujo campo ligado não tem dado no card não é oferecido à IA. Desligada (padrão) = a IA preenche todas as variáveis, como antes. Bit 21 da `feature_flags_ext_1` |
| `autonomia_agente_ia_por_caixa` (chave em `accounts.internal_attributes`, sem bit; `Autonomia::Agents::AgenteIaPorCaixa`, como a Fase 2 dos Agentes) | Aba "Agente de IA" por caixa (#1648): trocar quem atende primeiro (agente da plataforma ou de outro sistema) pela aba da caixa, aba de pessoas "Usuários", agentes de outro sistema na lista de Agentes (página própria e "Conectar"), lista de robôs sem os espelhos (#1626), `set_agent_bot` cru recusando caixa com agente da plataforma e área convivendo com agente de outro sistema (opção B). Desligada (padrão) = tudo como na main. Não aparece no `feature_flags_por_conta.rb`: conferir com `internal_attributes->>'autonomia_agente_ia_por_caixa'` |
| `relacionamentos_novo` | Relacionamentos, telas novas (#2894, épico #1240). **Virou o padrão na E9 (#2902)**: o código não lê mais a flag, a migration `20261118100000` a ligou em todas as contas e nas novas, e a entrada do `features.yml` ficou `deprecated` (o bit 45 da `feature_flags_ext_2` continua reservado). Voltar = `down` da migration (desliga só as contas que ela ligou) e reverter o PR |
| `agente_de_voz` | Agente de IA atende ligações de voz do WhatsApp (#3530): a linha e a gaveta "Ligações" da página do agente (quando atender, quantos toques, o que fala) e, nos PRs seguintes, a ponte de voz. Usa só a chave da OpenAI da conta, nunca a da plataforma. Só aparece com a `ligacoes_no_painel` também ligada (sem ela a caixa não tem a aba Ligações). Desligada (padrão) = a linha não aparece e a página não manda `ligacoes`. Bit 2 da `feature_flags_ext_3` |
| `agente_voz_live` | Agente de voz pelo GPT-Live (#3659, épico #3475): com a flag, as ligações que o agente de IA atende saem pelo motor de voz do GPT-Live (vozes `bossa` e `tempo`, ferramentas num backend `gpt-6-sol`, saudação gravada uma vez por agente e tocada ao atender, sotaque paulistano por padrão). Só faz efeito com a `agente_de_voz` ligada; a chave continua sendo só a da conta. Sem tela nova. Desligada (padrão) = a ligação sai pela OpenAI Realtime, igual a antes. A troca vale a partir da próxima ligação, nos dois sentidos. Posição 8 da `feature_flags_ext_3` (1 << 7 = 128) |
| `conectar_site_novo` | Conectar o chat do site na tela nova (#3910): o endereço do site, o código para quem cuida dele, Quem atende e Pronto; com ela, quem administra os canais recebe no sino o aviso de que o chat apareceu no site (#3931). Conta nova nasce ligada pela migration `20261216122900` (#3948); as que já existem são ligadas pela Orquestração. Desligada = o formulário antigo e nenhum aviso. Posição 18 da `feature_flags_ext_3` (1 << 17 = 131072) |
| `conectar_meta_novo` | Conectar o Instagram na tela nova (#3911): Conectar, Quem atende e Pronto. Conta nova nasce ligada pela migration `20261216122900` (#3948); as que já existem são ligadas pela Orquestração. Desligada = a tela antiga do Instagram. Posição 20 da `feature_flags_ext_3` (1 << 19 = 524288) |
| `conectar_facebook_novo` | Conectar o Messenger do Facebook na tela nova (#3911): Conectar, Quem atende e Pronto, e o formulário do Facebook do onboarding. Separada da `conectar_meta_novo`. Conta nova nasce ligada pela migration `20261216134000` (#3957); as que já existem são ligadas pela Orquestração. Desligada = a tela antiga do Facebook. Posição 21 da `feature_flags_ext_3` (1 << 20 = 1048576) |
| `agente_sabe_de_onde_veio` | O agente sabe de que anúncio ou post a pessoa veio (#4012 e #4010, épico #4008): nas 24 horas depois do clique num anúncio da Meta, e nos 7 dias depois do privado a quem comentou, ele recebe o que o dono escreveu ali. O Agente de Cotação e quem é próximo do dono ficam fora. Conta nova nasce ligada pela migration `20261225095925`; as que já existem são ligadas pela Orquestração. Desligada = o agente deixa de receber essa origem; o resto do atendimento não muda. Posição 27 da `feature_flags_ext_3` (1 << 26 = 67108864) |
| `meta_ads_venda_na_conversa` | Vender na conversa (#4010, épico #4008): em Seus posts, a dona escreve num post ou anúncio do Instagram o que vende, e a atendente de IA responde no Direct com o preço e o link dela e avisa quem cuida da conta quando alguém quer comprar. Precisa também da `meta_ads_comentarios_ia` e da chave de IA da conta. Conta nova nasce ligada pela migration `20261225093000`; as que já existem são ligadas pela Orquestração. Desligada = a pergunta some do post, e quem já vendia ainda consegue parar. Posição 28 da `feature_flags_ext_3` (1 << 27 = 134217728) |
| `guia_por_voz` | Conversar com o Guia por voz (#4086, épico #4080): o botão "Conversar" no Guia, na mesma conversa do texto. Desligada (padrão) = o Guia só por texto. Posição 29 da `feature_flags_ext_3` (1 << 28 = 268435456) |
| `primeiros_passos_conversados` | Primeiros passos junto com o Guia (#4087, épico #4080): no primeiro acesso ele descobre o que a empresa faz e monta a conta com a pessoa. Desligada (padrão) = a lista de Primeiros passos de antes. Posição 30 da `feature_flags_ext_3` (1 << 29 = 536870912) |

### Do Chatwoot, oferecidas aos clientes

`companies`, `data_import`, `api_and_webhooks`, `branded_email_templates`, `delayed_automations`,
`whatsapp_manual_transfer`, `whatsapp_reconfigure` (marcada `deprecated` no Chatwoot), `whatsapp_embedded_signup_inbox_creation`, `audit_log_ip_address`,
`channel_voice`, `csat_review_notes`, `ip_lookup`, além das que já estão em todas as contas.

### Do Chatwoot, que a plataforma não usa

- **Captain** (`captain_integration`, `captain_integration_v2`, `captain_document_auto_sync`): IA do Chatwoot
  Enterprise, `premium`. A chave está ligada desde 23/12/2026, mas o menu e o cartão de Configurações não aparecem
  (`FORA_DO_MENU` e `SAIRAM_DAS_CONFIGURACOES`). O fork tem os Agentes Autonom.ia no lugar e não toca no Captain
  ([autonomia_agents_plan.md](autonomia_agents_plan.md)). Fica de fora: análise de template do WhatsApp com IA e os
  medidores de crédito do Captain no Billing. `CAPTAIN_OPEN_AI_API_KEY` é só a chave reserva da IA do CRM e não liga o
  Captain.
- Demais `premium` sem uso: `advanced_search`, `saml`, `sla`, `custom_tools`, `advanced_assignment`,
  `conversation_required_attributes`.

### Do Chatwoot, internas: não ligar

Marcadas `chatwoot_internal` no `features.yml`: chaves da operação da nuvem do Chatwoot.

- **`crm_v2`**: com ela, contatos, busca, filtros, exportação e o resumo de Relacionamentos mostram só
  `contact_type = 'lead'` (`Contact.resolved_contacts`). Desde o #1166 o lead vira cliente no ganho da venda; ligar
  `crm_v2` esconderia os clientes.
- `search_with_gin`, `advanced_search_indexing`, `inbox_view`, `reply_mailer_migration`, `unread_count_for_filters`,
  `captain_v1_action_classifier`, `help_center_embedding_search`, `shopify_integration`, `contact_chatwoot_support_team`,
  `conversation_unread_counts`.

## Estado em 09/10/2026

Contas ativas: hub2you 15 (1, 3, 5, 6, 16, 17, 18, 27, 40, 43, 44, 45, 47, 48, 50); autonomia 7 (1, 2, 16, 17, 18,
20, 23). Só as flags ligadas em parte das contas.

### autonomia

| Flag | Ligadas | Sem a flag |
|---|---|---|
| `email_template_import` (nossa) | 0/7 | todas |
| `instagram_assisted_onboarding` (nossa) | 2/7 | 2, 16, 17, 18, 20 |
| `meta_ads_hub` (nossa) | 5/7 | 16, 23 |
| `relationships_company_media` (nossa) | 5/7 | 16, 23 |
| `relationships_attributes`, `relationships_navigation` (nossas) | 6/7 | 23 |
| `whatsapp_reconfigure` | 1/7 | todas menos 16 |
| `branded_email_templates` | 2/7 | 16, 17, 18, 20, 23 |
| `audit_log_ip_address` | 3/7 | 16, 17, 20, 23 |
| `api_and_webhooks` | 4/7 | 16, 17, 18 |
| `data_import` | 4/7 | 16, 18, 23 |
| `companies`, `delayed_automations` | 5/7 | 16, 23 |
| `whatsapp_manual_transfer`, `whatsapp_embedded_signup_inbox_creation` | 6/7 | 23 |

### hub2you

| Flag | Ligadas | Sem a flag |
|---|---|---|
| `instagram_assisted_onboarding` (nossa) | 2/15 | todas menos 16 e 18 |
| `meta_ads_hub`, `email_template_import` (nossas) | 14/15 | 5 |
| `channel_voice`, `csat_review_notes`, `data_import` | 14/15 | 5 |
| `api_and_webhooks` | 14/15 | 3 |
| `branded_email_templates` | 14/15 | 50 |
| `ip_lookup` | 14/15 | 1 |

`crm_v2` e o Captain estão desligados em todas as contas das duas stacks, como deve ser.

## Pilotos em aberto

Cada linha precisa de uma decisão do Rodrigo: liberar para todas, manter em piloto até uma data, ou é proposital
(conta de teste, conta sem o canal). A Orquestração traz a lista quando a data vence.

| Flag | Stack | Contas | Decisão | Até |
|---|---|---|---|---|
| `instagram_assisted_onboarding` | as duas | hub2you 16, 18; autonomia 1, 23 | aposentada (#3860): desligar em todas | |
| `email_template_import` | autonomia | nenhuma | pendente | |
| `crm_booking_v2` (dona: sessão Agendamento CRM, #1187) | as duas | hub2you 1 (desde 11/10/2026) e 16 (desde 10/10/2026); autonomia 1 (desde 11/10/2026) | piloto: Hub2You 1 e 16 + Autonom.ia 1. **Condição para ligar em contas novas: #1303 no ar** (teto global no desenho da prévia do link, conferência do tipo real das logos, inclusive a de fundo escuro, e da foto; identidade salva validada). Consentimento decidido pelo Rodrigo em 11/10 (#1271): marcação pela equipe = o cliente combinou o horário com a atendente; "Avisar o cliente" vem ligado com a frase de orientação, o aviso diz quem marcou e o motivo fica registrado na reunião (`metadata.notice_basis`). Aviso por WAHA só em conta com o app da WAHA instalado (definições `waha_whatsapp_*` presentes); o teste real do #1275 é na conta 16 (HUBBER COMUNIDADE); o fallback por telefone na resposta não tem prova com envio real. Falta o teste do Rodrigo pelo playbook para decidir a liberação nas demais contas | |
| `autonomia_agente_ia_por_caixa` (dona: sessão Agentes IA, #1648) | hub2you | 1, 16 e 18 (nasce ligada no piloto; ligar pela Orquestração, por psql, com OK do Rodrigo) | piloto | |
| flags que faltam na conta 23 do autonomia | autonomia | 23 | pendente: a causa (conta nova sem as flags do fork) foi corrigida no #1175 só para contas novas; conferir a 23 em produção | |
| flags que faltam na conta 5 do hub2you | hub2you | 5 | pendente | |
