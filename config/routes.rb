Rails.application.routes.draw do
  get '/auth/autonomia', to: 'autonomia/auth#start'
  get '/auth/autonomia/callback', to: 'autonomia/auth#callback'
  get '/app/auth/callback', to: 'autonomia/auth#callback'
  get '/register/callback', to: 'autonomia/registration_callbacks#show'

  # AUTH STARTS
  mount_devise_token_auth_for 'User', at: 'auth', controllers: {
    confirmations: 'devise_overrides/confirmations',
    passwords: 'devise_overrides/passwords',
    sessions: 'devise_overrides/sessions',
    token_validations: 'devise_overrides/token_validations',
    omniauth_callbacks: 'devise_overrides/omniauth_callbacks'
  }, via: [:get, :post]

  post 'resend_confirmation', to: 'auth/resend_confirmations#create'

  ## renders the frontend paths only if its not an api only server
  if ActiveModel::Type::Boolean.new.cast(ENV.fetch('CW_API_ONLY_SERVER', false))
    root to: 'api#index'
  else
    root to: 'dashboard#index'

    get '/accept-invitation', to: 'dashboard#index'
    get '/login', to: redirect('/auth/autonomia?prompt=login')
    get '/app', to: 'dashboard#index'
    # Shareable install link for the Captain tools catalog; the dashboard picks the account and assistant
    get '/captain/toolsets/install', to: redirect(status: 302) { |_params, request|
      "/app/captain/toolsets/install?#{request.params.slice(:source).to_query}"
    }
    get '/app/*params', to: 'dashboard#index'
    get '/app/accounts/:account_id/settings/inboxes/new/twitter', to: 'dashboard#index', as: 'app_new_twitter_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/microsoft', to: 'dashboard#index', as: 'app_new_microsoft_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/instagram', to: 'dashboard#index', as: 'app_new_instagram_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/tiktok', to: 'dashboard#index', as: 'app_new_tiktok_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_twitter_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_email_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_instagram_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_tiktok_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_instagram_inbox_settings'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_tiktok_inbox_settings'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_email_inbox_settings'
    get '/app/accounts/:account_id/onboarding/inbox-setup', to: 'dashboard#index', as: 'app_onboarding_inbox_setup'

    resource :widget, only: [:show]
    namespace :survey do
      resources :responses, only: [:show]
    end
    resource :slack_uploads, only: [:show]

    # Public, unauthenticated Calendly-style booking page (CRM S6). The opaque
    # slug is the only identifier; the Vue app fetches data over the
    # Public::Api::V1 JSON endpoints below. The /confirm variant renders the same
    # page; the Vue app detects the /confirm path + token query and confirms the
    # email-verified booking.
    get '/book/:slug', to: 'public_booking/pages#show', as: :public_booking_page
    get '/book/:slug/confirm', to: 'public_booking/pages#show', as: :public_booking_confirm_page
    # Imagem de prévia do link (#1282): o `og:image` das páginas de agendamento. A versão no caminho só decide o cache.
    get '/book/:slug/preview/:version', to: 'public_booking/preview_images#show', as: :public_booking_preview_image,
                                        defaults: { format: :png }, constraints: { format: 'png' }
    # Link curto próprio (#1282, #1299): `/a/<conta>/<página>` abre a página; `/a/<conta>/<página>/<pessoa>`, o link
    # de uma pessoa. O formato antigo (`/a/<página>` e `/a/<página>/<pessoa>`) cai nas mesmas rotas: quem decide o que
    # cada pedaço é fica em `Crm::BookingV2::ShortLink.resolve`.
    get '/a/:first(/:second(/:third))', to: 'public_booking/pages#short', as: :public_booking_short_page
    # Link por cliente e de gestão da reunião (#1189/#1190): sempre a página v2.
    get '/b/:code', to: 'public_booking/pages#invite', as: :public_booking_invite_page
    # "Meus seguros" (#4145): a página que o segurado abre pelo link do WhatsApp. O segredo do link nunca vem no endereço.
    get '/meus-seguros/:publico', to: 'meus_seguros/paginas#show', as: :meus_seguros_pagina
    post '/meus-seguros/:publico/abrir', to: 'meus_seguros/paginas#abrir'
    post '/meus-seguros/:publico/link_novo', to: 'meus_seguros/paginas#link_novo'
    get '/meus-seguros/:publico/pdf/:id', to: 'meus_seguros/paginas#pdf'
    get '/l/:code', to: 'public/tracked_links#show', as: :public_tracked_link
    # Kit do desenvolvedor do link de site (CA-1.6, #1068).
    get '/l/:code/kit', to: 'public/tracked_link_kits#show', as: :public_tracked_link_kit
  end

  # Links do privado de 18 e 19/12/2026 (#4001): levam direto ao arquivo. Fora do
  # bloco do painel, porque o link vale em qualquer servidor.
  get '/arquivo/:signed_id', to: 'public/arquivos_do_privado#show', as: :public_arquivo_do_privado

  # Aviso de clique de uma página (modo site do link, #1011): sendBeacon + preflight.
  post '/l/:code/clicks', to: 'public/tracked_link_signals#create', as: :public_tracked_link_signals, format: false
  match '/l/:code/clicks', to: 'public/tracked_link_signals#preflight', via: :options, format: false
  get '/google_conversions/:token.csv', to: 'public/google_conversions#show', as: :public_google_conversions
  get '/health', to: 'health#show'
  get '/robots.txt', to: 'robots#show', format: false
  get '/api', to: 'api#index'
  get '/api/v1/autonomia/product-invitations/validate', to: 'public/api/v1/autonomia/product_invitations#validate'
  namespace :api, defaults: { format: 'json' } do
    namespace :v1 do
      namespace :autonomia do
        namespace :connect do
          resource :agents, only: [] do
            get :accounts
            post :integration, action: :create
            post 'integration/rotate', action: :rotate
            delete :integration, action: :destroy
          end
        end
      end

      # ----------------------------------
      # start of account scoped api routes
      resources :accounts, only: [:create, :show, :update] do
        member do
          post :update_active_at
          get :cache_keys
        end

        scope module: :accounts do
          if ChatwootApp.enterprise?
            resources :monitors, only: [:index, :show, :create, :update, :destroy] do
              collection do
                post :preview
                get 'preview/:token', action: :preview_status
              end
              member do
                get :timeseries
                get :conversations
                post :retry_evaluations
                post :resume
              end
            end
          end
          namespace :actions do
            resource :contact_merge, only: [:create]
          end
          resource :bulk_actions, only: [:create]
          resource :onboarding, only: [:update] do
            get :help_center_generation
          end
          # Central de Ajuda da plataforma (#501): leitura para todas as contas.
          resources :central_de_ajuda, only: [:index, :show], path: 'central-de-ajuda', controller: 'central_de_ajuda' do
            get :busca, on: :collection
            get :busca_inteligente, on: :collection
          end
          # Tela inicial da caixa (#1801): o resumo do dia, só leitura.
          get 'tela_inicial/resumo', to: 'tela_inicial#resumo'
          # Primeiros passos junto com o Guia (#4087): a empresa, a montagem, a correção e o ensaio.
          resource :primeiros_passos, only: [:show, :create, :destroy], controller: 'primeiros_passos' do
            # O "oi" que o agente responde antes de ser ligado.
            resource :teste, only: [:show, :create, :update], module: 'primeiros_passos', controller: 'testes' do
              post :tentar
              post :mandar
              post :ligar
            end
            # A chave da OpenAI da pessoa, para o agente atender todos.
            resource :chave, only: [:create], module: 'primeiros_passos', controller: 'chaves'
            # O primeiro dia de quem não administra a conta.
            resource :colega, only: [:show], module: 'primeiros_passos', controller: 'colegas'
          end
          # Trilha de onboarding (épico #485): progresso pelo estado real da conta.
          resources :onboarding_progress, only: [:index], path: 'onboarding/progress' do
            member do
              post :skip
              post :resume
            end
          end
          resources :agents, only: [:index, :create, :update, :destroy] do
            post :bulk_create, on: :collection
          end
          namespace :captain do
            resource :preferences, only: [:show, :update]
            resources :assistants do
              member do
                delete :avatar
                post :playground
                get :metrics
                get :faq_stats
                get :summary
                get :drilldown
              end
              resource :stats, only: [], controller: :assistant_stats do
                get :drilldown
                get :overview
                get :overview_summary
                get :resolution_flow
                get :resolution_trend
              end
              collection do
                get :tools
              end
              resources :inboxes, only: [:index, :create, :destroy], param: :inbox_id
              resources :scenarios do
                post :tool_suggestions, on: :collection
              end
            end
            resources :agent_sessions, only: [:show]
            resources :assistant_responses do
              get :drilldown, on: :member
            end
            resources :faq_suggestions, only: [:index, :show, :update] do
              post :approve, on: :member
              post :dismiss, on: :member
            end
            resources :message_reports, only: [:create]
            resources :bulk_actions, only: [:create]
            resources :copilot_threads, only: [:index, :create] do
              post :stop, on: :member
              resources :copilot_messages, only: [:index, :create]
            end
            resources :copilot_runs, only: [] do
              post :approve, on: :member
              post :reject, on: :member
            end
            resources :custom_tools do
              post :test, on: :collection
            end
            resources :mcp_servers, only: [:index, :show, :create, :update, :destroy] do
              post :discover, on: :collection
              member do
                get :live_tools
                get :authorization_url
                post :approve_tool
              end
            end
            resource :tools_manifest, only: [] do
              get :installed
              post :preview
              post :install
              delete :uninstall
            end
            resources :documents, only: [:index, :show, :create, :destroy] do
              post :sync, on: :member
              get :drilldown, on: :member
            end
            resource :tasks, only: [], controller: 'tasks' do
              post :rewrite
              post :summarize
              post :reply_suggestion
              post :label_suggestion
              post :follow_up
            end
          end
          resource :saml_settings, only: [:show, :create, :update, :destroy] do
            post :refresh
          end
          resources :agent_bots, only: [:index, :create, :show, :update, :destroy] do
            delete :avatar, on: :member
            post :reset_access_token, on: :member
            post :reset_secret, on: :member
          end
          resources :contact_inboxes, only: [] do
            collection do
              post :filter
            end
          end
          resources :assignable_agents, only: [:index]
          resource :audit_logs, only: [:show]
          resources :callbacks, only: [] do
            collection do
              post :register_facebook_page
              get :register_facebook_page
              post :facebook_pages
              post :reauthorize_page
            end
          end
          resources :canned_responses, only: [:index, :create, :update, :destroy]
          # Seus posts (#2302, F1 #2304): os números do perfil e os posts do Instagram e da Página das caixas.
          get :seus_posts, to: 'seus_posts#index'
          # F2 (#2305): o post, os comentários dele e as ações (?perfil= em todos).
          get 'seus_posts/posts/:post_id', to: 'seus_posts_comentarios#show'
          get 'seus_posts/posts/:post_id/comments', to: 'seus_posts_comentarios#index'
          post 'seus_posts/posts/:post_id/comments/:comment_id/reply', to: 'seus_posts_comentarios#reply'
          post 'seus_posts/posts/:post_id/comments/:comment_id/private_reply', to: 'seus_posts_comentarios#private_reply'
          post 'seus_posts/posts/:post_id/comments/:comment_id/private_reply/release', to: 'seus_posts_comentarios#release_private_reply'
          post 'seus_posts/posts/:post_id/comments/:comment_id/hide', to: 'seus_posts_comentarios#hide'
          delete 'seus_posts/posts/:post_id/comments/:comment_id', to: 'seus_posts_comentarios#destroy'
          # IA cuida dos comentários do post (#2212, B1).
          get 'seus_posts/cuidados', to: 'seus_posts_cuidado#cuidados'
          put 'seus_posts/cuidados', to: 'seus_posts_cuidado#mudar_todos'
          get 'seus_posts/posts/:post_id/cuidado', to: 'seus_posts_cuidado#show'
          get 'seus_posts/posts/:post_id/cuidado/post', to: 'seus_posts_cuidado#ler_post'
          put 'seus_posts/posts/:post_id/cuidado', to: 'seus_posts_cuidado#update'
          post 'seus_posts/posts/:post_id/cuidado/previa', to: 'seus_posts_cuidado#previa'
          post 'seus_posts/posts/:post_id/cuidado/promessa', to: 'seus_posts_cuidado#promessa'
          post 'seus_posts/posts/:post_id/cuidado/rascunho', to: 'seus_posts_cuidado#rascunho'
          post 'seus_posts/posts/:post_id/cuidado/foto', to: 'seus_posts_cuidado#foto'
          put 'seus_posts/posts/:post_id/cuidado/foto', to: 'seus_posts_cuidado#corrigir_foto'
          post 'seus_posts/posts/:post_id/cuidado/ler_antigos', to: 'seus_posts_cuidado#ler_antigos'
          post 'seus_posts/posts/:post_id/cuidado/comentarios/:comment_id/privado', to: 'seus_posts_cuidado#mandar_privado'
          post 'seus_posts/posts/:post_id/cuidado/mandar_de_novo', to: 'seus_posts_cuidado#mandar_de_novo'
          post 'seus_posts/posts/:post_id/cuidado/mandar_a_quem_pediu', to: 'seus_posts_cuidado#mandar_a_quem_pediu'
          put 'seus_posts/posts/:post_id/cuidado/venda', to: 'seus_posts_cuidado#vender'
          delete 'seus_posts/posts/:post_id/cuidado/venda', to: 'seus_posts_cuidado#parar_de_vender'
          post 'seus_posts/posts/:post_id/cuidado/venda/exemplo', to: 'seus_posts_cuidado#exemplo_da_venda'
          post 'seus_posts/posts/:post_id/cuidado/agente', to: 'seus_posts_cuidado#criar_agente'
          post 'seus_posts/posts/:post_id/cuidado/agente/ensaio', to: 'seus_posts_cuidado#ensaiar_agente'
          get 'seus_posts/posts/:post_id/resumo', to: 'seus_posts_cuidado#resumo'
          # Como a pessoa quer ser avisada quando alguém quer comprar no Direct (#4010).
          get 'avisos_da_venda', to: 'avisos_da_venda#show'
          put 'avisos_da_venda', to: 'avisos_da_venda#update'
          # Quem espera uma pessoa da equipe no Direct, de todos os posts, e a volta de quem respondia ali (#4010).
          get 'vendas_no_direct', to: 'vendas_no_direct#index'
          put 'vendas_no_direct/visto', to: 'vendas_no_direct#visto'
          put 'vendas_no_direct/:id/chamada', to: 'vendas_no_direct#chamada'
          post 'vendas_no_direct/volta', to: 'vendas_no_direct#volta'
          # O cuidado de cada post ou anúncio como cartão em Agentes (#2469, PR 3a do #2436).
          get 'agentes_do_post', to: 'agentes_do_post#index'
          get 'agentes_do_post/anuncios', to: 'agentes_do_post#anuncios'
          get 'agentes_do_post/:id', to: 'agentes_do_post#show'
          put 'agentes_do_post/:id/estado', to: 'agentes_do_post#estado'
          post 'agentes_do_post/:id/testar', to: 'agentes_do_post#testar'
          get 'agentes_do_post/:id/materiais', to: 'agentes_do_post_materiais#index'
          post 'agentes_do_post/:id/materiais', to: 'agentes_do_post_materiais#create'
          delete 'agentes_do_post/:id/materiais/:material_id', to: 'agentes_do_post_materiais#destroy'
          resources :automation_rules, only: [:index, :create, :show, :update, :destroy] do
            post :clone
            post :ensaio, on: :member
          end
          resources :macros, only: [:index, :create, :show, :update, :destroy] do
            post :execute, on: :member
          end
          resources :sla_policies, only: [:index, :create, :show, :update, :destroy]
          resources :custom_roles, only: [:index, :create, :show, :update, :destroy]
          resources :agent_capacity_policies, only: [:index, :create, :show, :update, :destroy] do
            scope module: :agent_capacity_policies do
              resources :users, only: [:index, :create, :destroy]
              resources :inbox_limits, only: [:create, :update, :destroy]
            end
          end
          resources :campaigns, only: [:index, :create, :show, :update, :destroy] do
            if ChatwootApp.enterprise?
              get 'analytics/metrics', to: 'campaigns/analytics#metrics'
              get 'analytics/contacts', to: 'campaigns/analytics#contacts'
            end
          end
          resources :whatsapp_api_campaigns, only: [:index, :create, :show] do
            member do
              post :pause
              post :resume
              post :cancel
            end
          end
          resources :campaign_imports, only: [:index, :create, :show, :destroy] do
            member do
              post :confirm
              post :undo_labels
              get :download
              patch :columns, to: 'campaign_import_audiences#columns'
              patch :companies, to: 'campaign_import_audiences#companies'
              get :variable_suggestions, to: 'campaign_import_audiences#variable_suggestions'
              post :variable_coverage, to: 'campaign_import_audiences#variable_coverage'
              patch :channels, to: 'campaign_import_audiences#channels'
              get :problem_rows, to: 'campaign_import_audiences#problem_rows'
              get :sample_contact, to: 'campaign_import_audiences#sample_contact'
              get :contacts, to: 'campaign_import_audiences#contacts'
              get :people_sheet, to: 'campaign_import_audiences#people_sheet'
            end
          end
          # #3063: limite de mensagens por cliente e horário de envio da conta (campanhas e Automação livre).
          resource :ritmo_de_envio, only: [:show, :update], controller: 'ritmo_de_envio'
          namespace :campaign_journey do
            resources :campaigns, only: [:create]
            # #2277: novo público pedindo em palavras (a IA da conta lê as conversas).
            resources :conversation_audiences, only: [:create, :show] do
              get :status, on: :collection
              member do
                post :answer
                post :start
                post :stop
                post :resume
                get :conversation
                post :save
              end
            end
            resources :drafts, only: %i[index show create update destroy] # #1898
            resources :contact_origins, only: [:show]
            resources :campaign_names, only: [:index]
            resources :recipient_previews, only: [:create]
            resources :email_medicoes, only: [:update] # #3098
            resource :overview, only: [:show]
            get 'campaign_pauses', to: 'campaign_pauses#index', as: :campaign_pauses # #1332
            post 'campaign_pauses/:id/resume', to: 'campaign_pauses#resume', as: :campaign_pause_resume # #1329
            get 'conversa_aberta', to: 'conversa_aberta#show', as: :conversa_aberta # #1335
            post 'conversa_aberta/escrever', to: 'conversa_aberta#escrever', as: :conversa_aberta_escrever # #1335
            scope 'results/:channel/:id', controller: :results do
              get '/', action: :show, as: :result
              get :recipients, as: :result_recipients
              get :export, as: :result_export
              get :period, as: :result_period
              post :vencedora, controller: :vencedoras, action: :create, as: :result_vencedora # #3099
            end
          end
          # Importar contatos (#1006): the journey's contact import (fork controller).
          resources :contact_imports, only: [:index, :create, :show, :destroy] do
            member do
              patch :columns
              patch :companies
              post :confirm
              get :download
            end
          end
          resources :ai_requests, only: [:show]
          # Opções de campanha CTWA (filtros de Conversas e Kanban) — fora do
          # namespace :crm de propósito: não depende do gate ensure_crm_enabled.
          resources :ctwa_campaigns, only: [:index]
          resources :ctwa_tracked_links, only: [:index, :create, :update, :destroy]
          namespace :crm do
            get 'contacts/:contact_id/opportunities', to: 'contact_opportunities#index'
            # LGPD (#2096): excluir o contato apagando os cards ou mantendo-os sem dado pessoal, só administrador; a
            # prévia lista os cards para a janela perguntar.
            post 'contacts/:contact_id/permanent_delete', to: 'contacts/permanent_deletions#create'
            get 'contacts/:contact_id/permanent_delete_preview', to: 'contacts/permanent_deletions#preview'
            # Este contato é (#2084/#2085): interessado, parceiro do mercado ou não é negócio; só com a flag contato_relacao.
            get 'contacts/:contact_id/relacao', to: 'contacts/relacoes#show'
            put 'contacts/:contact_id/relacao', to: 'contacts/relacoes#update'
            get 'companies/:company_id/opportunities', to: 'company_opportunities#index' if ChatwootApp.enterprise?
            resources :pipelines, only: [:index, :create, :show, :update, :destroy] do
              # Excluir de vez um funil arquivado (#2096), só administrador.
              post :permanent_delete, on: :member, to: 'pipelines/permanent_deletions#create'
              get :permanent_delete_preview, on: :member, to: 'pipelines/permanent_deletions#preview'
              resources :stages, only: [:index, :create]
              resources :inboxes, controller: 'pipeline_inboxes', only: [:index, :create, :destroy], param: :inbox_id
              resource :ai_settings, only: [:show, :update], controller: 'ai_settings' do
                post :improve_criteria
                # #1920: raio-x das frases antes de salvar e "Melhorar com IA" do "quando usar".
                post :criteria_xray
                post :improve_when_to_use
              end
              # Funil arquivado (#2095): restaurar e a prévia do arquivamento.
              member do
                post :restore
                get :archive_preview
              end
            end
            # Funil ainda não salvo (#1384): critério padrão e IA das etapas.
            resource :stage_criteria, only: [], controller: 'stage_criteria' do
              get :defaults
              post :improve
            end
            resources :stages, only: [:update, :destroy] do
              post :reorder, on: :collection
              resources :stage_automations, only: [:index, :create]
            end
            resources :stage_automations, only: [:show, :update, :destroy] do
              resources :steps, controller: 'stage_automation_steps', only: [:create, :update, :destroy]
            end
            # #2499 F6.5/F6.3: as automações do motor novo na etapa e no card (o que roda, o que já fez, parar só no card).
            get 'stages/:stage_id/automacoes', to: 'stage_automacoes#index'
            get 'cards/:card_id/automacoes', to: 'cards/automacoes#index'
            post 'cards/:card_id/automacoes/:id/parar', to: 'cards/automacoes#parar'
            post 'cards/bulk', to: 'cards/bulk#create'
            # Excluir de vez cards arquivados (#2096), um ou vários, só administrador.
            post 'cards/permanent_delete', to: 'cards/permanent_deletions#create'
            get 'cards/owner_options', to: 'cards#owner_options'
            get 'cards/summaries', to: 'cards/summaries#index'
            # Arquivados (#2095): a lista e restaurar vários.
            get 'cards/archived', to: 'cards/archived#index'
            post 'cards/restore', to: 'cards/restores#create'
            get 'cards/upcoming_meetings', to: 'cards/upcoming_meetings#index'
            resources :cards, only: [:index, :create, :show, :update, :destroy] do
              resource :contact, only: [:create], controller: 'cards/contacts'
              post :from_conversation, on: :collection
              get :export, on: :collection
              member do
                post :move
                post :close
                post :restore
                post :link_conversation
                post :unlink_conversation
                post :link_contact
                post :unlink_contact
                get :current_ai_suggestion
                post :evaluate_ai
                post :summarize
                post :reset_auto_followup
              end
            end
            resources :ai_suggestions, only: [] do
              member do
                post :accept
                post :dismiss
              end
            end
            resources :follow_ups, only: [:index, :create, :show, :update, :destroy] do
              collection do
                get :messaging_window
                get :reminders
              end
              member do
                post :complete
                post :cancel
                post :dismiss_reminder
                post :reschedule
              end
            end
            # #1460: lembrete que repete (ver, mudar esta e as próximas, pausar, retomar, encerrar).
            resources :follow_up_series, only: [:show, :update] do
              member do
                post :pause
                post :resume
                post :end, action: :finish
              end
            end
            resources :meetings, only: [:index, :create, :show, :update, :destroy] do
              member do
                post :sync
                post :record_outcome
                post :summarize
                # Dia da reunião (#1193): "Lembrar" e "Enviar link para marcar outro horário".
                post :remind, to: 'meeting_actions#remind'
                post :rebook_link, to: 'meeting_actions#rebook_link'
              end
              collection do
                post :suggest_times
                post :draft_invite
              end
            end
            resources :service_schedules, only: [:index, :create, :update, :destroy]
            resources :meta_conversions, only: [:index] do
              get :summary, on: :collection
            end
            resource :google_conversion_feed, only: [:create]
            resource :meta_ads_connection, only: [:show, :update, :destroy] do
              post :facebook_login
              get :ad_accounts
              get :pixels
              post :selection
              patch :destinations
              get :funnels
              patch :funnel
              post :suggest_stages
              post :insights
              get :panel
              get :panel_ad
              get :panel_list
            end
            # Anúncios da Meta F4 (#1100): ação do dia e mensagem sugerida pela IA; resumo e alerta no WhatsApp.
            scope 'meta_ads_connection' do
              # Relatório baixado (#1960): PDF ou planilha do painel no período.
              get :report, to: 'meta_ads_reports#show'
              # Seus posts (#2199): resultado orgânico da Página e do Instagram.
              get :organico, to: 'meta_ads_organico#show'
              post :daily_action, to: 'meta_ads_ai#daily_action'
              post :quote_message, to: 'meta_ads_ai#quote_message'
              get :whatsapp_report, to: 'meta_ads_whatsapp_reports#show'
              patch :whatsapp_report, to: 'meta_ads_whatsapp_reports#update'
              post 'whatsapp_report/test', to: 'meta_ads_whatsapp_reports#test_send'
              # Gestão mínima do anúncio (#2161): situação, pausar/ativar, post da Página e Páginas da conexão.
              get 'ads/:ad_id/management', to: 'meta_ads_ad_management#show'
              post 'ads/:ad_id/status', to: 'meta_ads_ad_management#status'
              get :pages, to: 'meta_ads_ad_management#pages'
              # Login único (#2338): a Página vem do mesmo login dos Anúncios.
              get :paginas, to: 'meta_ads_pagina#index'
              post :pagina, to: 'meta_ads_pagina#create'
              # Instagram pelo login único (#2406).
              post :instagram, to: 'meta_ads_instagram#create'
              # Destino (#2338): ligar a página do site sem sair de Anúncios.
              get :site_pages, to: 'meta_ads_site_pages#index'
              post :site_pages, to: 'meta_ads_site_pages#create'
              get :create_options, to: 'meta_ads_creation#options'
              get :boost_posts, to: 'meta_ads_creation#boost_posts'
              post :media, to: 'meta_ads_creation#media'
              post :ads, to: 'meta_ads_creation#create'
              post :post_media, to: 'meta_ads_creation#post_media'
              post :posts, to: 'meta_ads_creation#publish'
              get 'ads/:ad_id/budget', to: 'meta_ads_creation#budget'
              patch 'ads/:ad_id/budget', to: 'meta_ads_creation#update_budget'
              get :paused_ads, to: 'meta_ads_creation#paused'
              # Cuidar do anúncio criado aqui (#2778): duplicar e trocar a foto ou o texto.
              post 'ads/:ad_id/copies', to: 'meta_ads_ad_care#copy'
              put 'ads/:ad_id/creative', to: 'meta_ads_ad_care#creative'
              # Comentários do anúncio no Instagram (#2196): ler, responder, ocultar, apagar e responder no privado.
              get 'ads/:ad_id/instagram_comments', to: 'meta_ads_instagram_comments#index'
              post 'ads/:ad_id/instagram_comments/:comment_id/reply', to: 'meta_ads_instagram_comments#reply'
              post 'ads/:ad_id/instagram_comments/:comment_id/hide', to: 'meta_ads_instagram_comments#hide'
              post 'ads/:ad_id/instagram_comments/:comment_id/private_reply', to: 'meta_ads_instagram_comments#private_reply'
              post 'ads/:ad_id/instagram_comments/:comment_id/private_reply/release',
                   to: 'meta_ads_instagram_comments#release_private_reply'
              delete 'ads/:ad_id/instagram_comments/:comment_id', to: 'meta_ads_instagram_comments#destroy'
              # F5 (#1110): abrir, aceitar e dispensar cada ação do consultor.
              post 'advisor_actions/:id/open', to: 'meta_ads_advisor_actions#open'
              post 'advisor_actions/:id/accept', to: 'meta_ads_advisor_actions#accept'
              post 'advisor_actions/:id/dismiss', to: 'meta_ads_advisor_actions#dismiss'
              # Comentários do anúncio no Facebook (#2197): ler, responder como a Página, ocultar e apagar.
              get 'ads/:ad_id/facebook_comments', to: 'meta_ads_facebook_comments#index'
              post 'ads/:ad_id/facebook_comments/:comment_id/reply', to: 'meta_ads_facebook_comments#reply'
              patch 'ads/:ad_id/facebook_comments/:comment_id', to: 'meta_ads_facebook_comments#update'
              delete 'ads/:ad_id/facebook_comments/:comment_id', to: 'meta_ads_facebook_comments#destroy'
              # IA cuida dos comentários do anúncio (#2212, B2): o mesmo cuidado do post do Seus posts.
              get :cuidados, to: 'meta_ads_cuidado#cuidados'
              get 'ads/:ad_id/cuidado', to: 'meta_ads_cuidado#show'
              put 'ads/:ad_id/cuidado', to: 'meta_ads_cuidado#update'
              post 'ads/:ad_id/cuidado/previa', to: 'meta_ads_cuidado#previa'
              post 'ads/:ad_id/cuidado/promessa', to: 'meta_ads_cuidado#promessa'
              post 'ads/:ad_id/cuidado/ler_antigos', to: 'meta_ads_cuidado#ler_antigos'
              post 'ads/:ad_id/cuidado/comentarios/:comment_id/privado', to: 'meta_ads_cuidado#mandar_privado'
              post 'ads/:ad_id/cuidado/mandar_de_novo', to: 'meta_ads_cuidado#mandar_de_novo'
              post 'ads/:ad_id/cuidado/mandar_a_quem_pediu', to: 'meta_ads_cuidado#mandar_a_quem_pediu'
              put 'ads/:ad_id/cuidado/venda', to: 'meta_ads_cuidado#vender'
              delete 'ads/:ad_id/cuidado/venda', to: 'meta_ads_cuidado#parar_de_vender'
              post 'ads/:ad_id/cuidado/venda/exemplo', to: 'meta_ads_cuidado#exemplo_da_venda'
              post 'ads/:ad_id/cuidado/agente', to: 'meta_ads_cuidado#criar_agente'
              post 'ads/:ad_id/cuidado/agente/ensaio', to: 'meta_ads_cuidado#ensaiar_agente'
              post 'ads/:ad_id/cuidado/foto', to: 'meta_ads_cuidado#foto'
              put 'ads/:ad_id/cuidado/foto', to: 'meta_ads_cuidado#corrigir_foto'
              get 'ads/:ad_id/resumo', to: 'meta_ads_cuidado#resumo'
            end
            # Formulários dos anúncios (#2195): Páginas, formulários e para onde vai quem preenche.
            get 'meta_ads_lead_forms', to: 'meta_ads_lead_forms#index'
            post 'meta_ads_lead_forms/pages/:page_id/receive', to: 'meta_ads_lead_forms#receive'
            delete 'meta_ads_lead_forms/pages/:page_id/receive', to: 'meta_ads_lead_forms#stop'
            put 'meta_ads_lead_forms/forms/:form_id/destination', to: 'meta_ads_lead_forms#save_destination'
            delete 'meta_ads_lead_forms/forms/:form_id/destination', to: 'meta_ads_lead_forms#remove_destination'
            post 'meta_ads_lead_forms/forms/:form_id/bring_past', to: 'meta_ads_lead_forms#bring_past'
            get 'conversations/card_stages', to: 'cards#card_stages'
            get 'conversations/:conversation_id/card', to: 'cards#by_conversation'
            get 'conversations/:conversation_id/cards', to: 'conversation_cards#index'
            post 'conversations/:conversation_id/focus', to: 'conversation_cards#focus'
            # Decisão "a" (#1606): o assunto mudou com uma pessoa no nome; passar para a equipe do assunto ou ficar.
            post 'conversations/:conversation_id/repasse', to: 'conversation_cards#pass_subject'
            post 'conversations/:conversation_id/repasse/manter', to: 'conversation_cards#keep_subject'
            # Multifunil 5b (#1145): responder à sugestão de assunto da IA.
            post 'conversations/:conversation_id/subject_suggestions/:suggestion_id/accept', to: 'conversation_cards#accept_suggestion'
            post 'conversations/:conversation_id/subject_suggestions/:suggestion_id/dismiss', to: 'conversation_cards#dismiss_suggestion'
            get :kanban, to: 'kanban#index'
            # CRM › Números por papel (#1897): a visão "Só eu" de quem abre, atrás da flag `crm_numeros_lentes`.
            get :numeros, to: 'numeros#show'
            # Números › "De onde vieram os clientes" (#2001, F6 do #1871), atrás da flag `crm_numeros_origens`.
            get 'numeros/origens', to: 'numeros_origens#show'
            get 'numeros/origens/report', to: 'numeros_origens#report'
            # Metas do mês por pessoa (#1991, F4 do #1871): a gaveta "Metas do mês", atrás da flag `crm_metas`.
            get :metas, to: 'metas#show'
            put :metas, to: 'metas#update'
            scope :reports, controller: :reports do
              get :pipelines, action: :pipelines, as: :crm_report_pipelines
              get :summary, action: :summary, as: :crm_report_summary
              get :funnel, action: :funnel, as: :crm_report_funnel
              get :ai_vs_human, action: :ai_vs_human, as: :crm_report_ai_vs_human
              get :throughput, action: :throughput, as: :crm_report_throughput
              get :follow_ups, action: :follow_ups, as: :crm_report_follow_ups
              get :workload, action: :workload, as: :crm_report_workload
              get :meetings, action: :meetings, as: :crm_report_meetings
            end
            scope :ai_usage, controller: :ai_usage do
              get '/', action: :index
              get :export
            end
            get 'calendar/events', to: 'calendar#events'
            get 'calendar/available_slots', to: 'calendar#available_slots'
            get :inbox_settings, to: 'inbox_settings#index'
            patch 'inbox_settings/:inbox_id', to: 'inbox_settings#update'
            # Memória das IAs (#1601): o catálogo de chaves (admin) e os fatos do card com a procedência.
            get 'memoria/chaves', to: 'memoria_chaves#index'
            patch 'memoria/chaves/:id', to: 'memoria_chaves#update'
            get 'memoria/cards/:card_id/fatos', to: 'memoria_fatos#index'
            post 'memoria/cards/:card_id/fatos', to: 'memoria_fatos#create'
            post 'memoria/cards/:card_id/fatos/:id/nao_vale_mais', to: 'memoria_fatos#nao_vale_mais'
            post 'memoria/cards/:card_id/fatos/:id/aceitar', to: 'memoria_fatos#aceitar'
            post 'memoria/cards/:card_id/fatos/:id/destravar', to: 'memoria_fatos#destravar'
            get :caixas, to: 'caixas#index'
            get 'caixas/:inbox_id', to: 'caixas#show'
            put 'caixas/:inbox_id', to: 'caixas#update'
            # Leitura (#1140): quem receberia cada assunto com o que a tela marcou. POST porque leva a caixa inteira.
            post 'caixas/:inbox_id/quem_recebe', to: 'caixas#quem_recebe'
            get :meu_acesso, to: 'meu_acesso#show'
            resources :integration_tokens, only: [:index, :create, :destroy] do
              member do
                post :rotate
              end
            end
            resources :saved_views, only: [:index, :create, :update, :destroy]
            resources :booking_profiles, only: [:index, :create, :update, :destroy] do
              member do
                get :agent_links
                post :agent_links, action: :upsert_agent_link
                delete 'agent_links/:link_id', action: :destroy_agent_link
              end
            end
            # Agendamento WhatsApp-first (#1187): páginas novas (page_version 2), flag crm_booking_v2 + módulo agendamento.
            resources :booking_pages, only: [:index, :show, :create, :update, :destroy] do
              # Passar reuniões de uma pessoa para outra (#1195): prévia sem gravar e a passagem.
              collection do
                get :reassign_preview
                post :reassign
                # Marcar pela agenda no painel (#1265): páginas que servem, horários e a reunião.
                get :bookable, to: 'booking_page_meetings#index'
                # Link curto (#1282): o nome está livre? Sem nome, sugere um a partir do título.
                get :short_name, to: 'booking_page_short_names#show'
              end
              member do
                get :slots, to: 'booking_page_meetings#slots'
                post :meetings, to: 'booking_page_meetings#create'
                post :publish
                post :pause
                post :preview_token
                post :logo
                # Logo para fundo escuro (#1295): enviar a própria, ou tirar a enviada e voltar para a gerada.
                post :logo_dark
                delete :logo_dark, action: :destroy_logo_dark
                post :photo
                # Identidade salva da conta (#1289): usar na página e salvar a partir da página.
                post :apply_identity
                post :save_identity
                get :people
                put :people, action: :update_people
                post :test_invite
                # Modelos de aviso do WhatsApp oficial (#1272): sugestão da IA entre os aprovados da caixa.
                post :notice_template_suggestions
                # Texto dos avisos com IA (#1354): opções para um aviso, nada salvo.
                post :notice_text_suggestions
              end
            end
            # Meus horários (#1195): a própria pessoa ajusta dias e horas de agendamento e pausa a agenda.
            get :my_booking_hours, to: 'my_booking_hours#show'
            put :my_booking_hours, to: 'my_booking_hours#update'
            # Link por cliente (#1190): botão Agendar da conversa e do card.
            resources :booking_invites, only: [:index, :create, :destroy] do
              member do
                post :deliver
                post :copied
              end
            end
            # Painel de resultados do agendamento (#1194): números do período e "abriram e não marcaram".
            resource :booking_stats, only: [:show] do
              get :opened_not_booked
              post 'opened_not_booked/:invite_id/resend', action: :resend, as: :resend_opened_not_booked
            end
          end
          # #1702 — o "+" da conversa com a cara do canal: busca de endereço (Google) e formulários aprovados (Meta).
          namespace :conversa_canal do
            resources :lugares, only: [:index, :show]
            resources :ditados, only: [:create] do
              get :disponivel, on: :collection
            end
            resources :modelos_de_email, only: [:index, :show] do
              get :previa, on: :member
            end
            resources :pastas_do_email, only: [:show, :update, :destroy], param: :conversation_id
            resources :reacoes, only: [:create]
            # #1984 — Sim / Talvez / Não ao convite de reunião que chegou no e-mail (:id é o da mensagem).
            resources :convites_do_email, only: [:update]
            resources :encaminhamentos, only: [:index, :create]
            resources :formularios, only: [:index] do
              get :primeira_tela, on: :member
            end
          end
          namespace :autonomia do
            # #284 — feedback do ATENDENTE ("resposta errada") numa mensagem do agente. Aberto a qualquer
            # membro da conta (não é admin-only como o resto de agents/). Declarado ANTES de resources
            # :agents para nunca casar com agents/:id.
            post 'agents/message_reports', to: 'agents/message_reports#create'
            # #1181 — leituras da nova jornada de Agentes (atrás da flag autonomia_agents_journey).
            get 'numeros_da_semana', to: 'numeros_da_semana#index'
            get 'canais_ocupados', to: 'canais_ocupados#index'
            # #1648 — quem atende a caixa e a troca (aba "Agente de IA" da caixa). Sem a chave da conta
            # autonomia_agente_ia_por_caixa (Autonomia::Agents::AgenteIaPorCaixa), 404.
            get 'inboxes/:inbox_id/quem_atende', to: 'quem_atende#show'
            put 'inboxes/:inbox_id/quem_atende', to: 'quem_atende#update'
            # #2858 F2 — a vitrine de ferramentas prontas (flag agente_ferramentas_prontas_vitrine; sem ela, 404).
            resources :ferramentas_prontas, only: [:index, :update, :destroy] do
              collection do
                post :incluir
                post :experimentar
                # F7: o Experimente Premium roda em segundo plano; a tela acompanha o pedido.
                get 'experimentar/:pedido', action: :acompanhar, as: :acompanhar_experimento
                post :buscas_sem_resultado
                get :sugestoes
                post :dispensar
              end
            end
            resources :agents, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :test,    to: 'agents/playground#test'
                post :suggest, to: 'agents/playground#suggest'
                get  :analytics, to: 'agents/analytics#index'   # Fase F
                # #284 — lista de conversas por resultado (clique no número da aba Desempenho).
                get 'analytics/conversations', to: 'agents/analytics#conversations'
                patch :avatar
                delete :avatar
              end
              resources :sources, only: [:index, :create, :destroy], controller: 'agents/sources' do
                member { post :resync }
                resource :file, only: [:show], controller: 'agents/source_files'
              end
              # #1426 (tema 4b) — conferências do material (gaveta "O que sabe", Fase 2).
              get 'material', to: 'agents/material#show'
              post 'material/problemas/:problema_id/resolver', to: 'agents/material#resolver'
              # #1429 (tema 8, F3) — a base de seguros do agente: ler, comparar (antes e depois), atualizar e desfazer.
              get 'base', to: 'agents/base_de_seguros#show'
              post 'base/comparar', to: 'agents/base_de_seguros#comparar'
              post 'base/atualizar', to: 'agents/base_de_seguros#atualizar'
              post 'base/desfazer', to: 'agents/base_de_seguros#desfazer'
              # #1720 — o "Salvar" da gaveta Onde e quando: porta, áreas e janela numa transação só.
              put 'onde_atende', to: 'agents/onde_atende#update'
              # #4229 — a conversa chega a uma pessoa quando ele não sabe? E escolher quem recebe.
              get 'passagem', to: 'agents/passagem#show'
              put 'passagem', to: 'agents/passagem#update'
              # #4010 — o que o agente vende no Direct, escrito em cada post ou anúncio.
              get 'vendas', to: 'agents/vendas#index'
              # #2881 — as listas do modelo pronto de ramo pelo agente: o rascunho reaberto sem a conversa e, depois do
              # "Começar" (#2976), a página do agente (só perguntas e documentos).
              patch 'modelo_pronto', to: 'agents/modelo_pronto#update'
              # #3211 — o agente contratado do catálogo: os dados da corretora e o login do corretor na seguradora.
              patch 'contratado', to: 'agents/contratado#update'
              # #3719 PR 2 — o aceite e a parada da cobrança do agente contratado (só o administrador muda).
              get 'plano', to: 'agents/plano#show'
              post 'plano/aceitar', to: 'agents/plano#aceitar'
              post 'plano/parar', to: 'agents/plano#parar'
              get 'plano/historico', to: 'agents/plano#historico'
              resource :acesso_da_seguradora, only: [:show, :create], controller: 'agents/acesso_da_seguradora'
              # #3273 — a comissão da corretora no acesso: só PATCH (um `resource ... :update` criaria também o PUT).
              patch 'acesso_da_seguradora', to: 'agents/acesso_da_seguradora#update'
              resources :channels, only: [:index, :create, :destroy],
                                   controller: 'agents/channels', param: :inbox_id
              resources :tools, only: [:index, :show, :create, :update, :destroy],
                                controller: 'agents/tools' do
                post :test, on: :member
              end
              # #284 (2b) — sugestões de FAQ extraídas de conversas resolvidas (revisão pelo admin).
              resources :faq_suggestions, only: [:index], controller: 'agents/faq_suggestions' do
                member do
                  post :approve
                  post :ignore
                end
              end
              # G2 — histórico de versões da instrução + rollback atômico.
              resources :instruction_versions, only: [:index], controller: 'agents/instruction_versions'
              post 'instruction_versions/:version_id/restore',
                   to: 'agents/instruction_versions#restore'
              # Tema 14 (#1434) — quem o ajudante ajuda e quando chamar (atrás da chave da Fase 2).
              resource :ajuda, only: [:show, :update], controller: 'agents/ajuda'
              # #2251 — painel de desempenho (agente nosso ou, com ?origem=webhook, o robô de outro sistema) e a
              # exportação em PDF e planilha. Chave própria desempenho_view, atrás da flag agentes_painel_desempenho.
              get 'desempenho', to: 'agents/desempenho#show'
              get 'desempenho/exportar', to: 'agents/desempenho#exportar'
            end
            resources :build_threads, only: [:create, :show], controller: 'agents/build_threads' do
              member do
                post :messages
                # E2 — reexecuta a geração de uma thread failed/presa (novo build_token + SubmitJob).
                # Action retry_build porque `retry` é palavra reservada do Ruby.
                post :retry, action: :retry_build
                # #1428 (parte 3, piloto) — desfaz o último ajuste desta conversa (sem id de versão do cliente).
                post :desfazer
                # #2881 — o dono muda as listas do modelo pronto de ramo (perguntas, documentos, ferramentas) antes de começar.
                patch :modelo_pronto
              end
            end
            # #2881 — os modelos prontos de ramo que a conta pode usar (pacote `seguros` e a flag agente_modelos_seguro).
            get 'modelos_de_ramo', to: 'agents/modelos_de_ramo#index'
            # #3211 — os agentes prontos que a conta pode contratar (só as chaves) e o "Contratar".
            get 'contratados', to: 'contratados#index'
            post 'contratados/:modelo', to: 'contratados#create'
            # MULTIMODAL (Construtor/Ajustar): upload de imagem do builder (image-only, retorna signed_id;
            # não cria conhecimento). O turno referencia o signed_id; o Builder a lê inline no job.
            post 'builder_images', to: 'agents/builder_images#create'
            # Agent-facing copilot for a live conversation (V1, gated by the kanban key).
            post 'conversations/:conversation_id/copilot', to: 'conversation_copilot#create'
            # #1872 — o ✨ do editor de e-mail: o copiloto está disponível? E o texto sem conversa (gaveta Escrever).
            get 'copilot/status', to: 'text_copilot#status'
            post 'copilot/text', to: 'text_copilot#create'
            # Guia da Plataforma — onboarding/suporte read-only, global/auto-on por conta elegível.
            post 'guide/chat', to: 'guide#chat'
            # #572 — a pergunta vira job; a tela busca a resposta aqui.
            get 'guide/chat/:id', to: 'guide#resposta'
            post 'guide/acoes/preparar', to: 'guide#preparar_acao'
            post 'guide/acoes/executar', to: 'guide#executar_acao'
            post 'guide/acoes/repetir', to: 'guide#repetir_acao'
            post 'guide/acoes/recusar', to: 'guide#recusar_acao'
            # #855 — o que o Guia fez nos últimos 5 dias, e o desfazer.
            get 'guide/execucoes', to: 'guide#execucoes'
            # #857 — arquivo anexado na conversa com o Guia.
            post 'guide/arquivos', to: 'guide#arquivo'
            post 'guide/transcricao', to: 'guide#transcricao'
            post 'guide/execucoes/:id/desfazer', to: 'guide#desfazer'
            # #861 — a conversa com o Guia guardada: reabrir, listar e apagar.
            get 'guide/conversas', to: 'guide_conversas#index'
            get 'guide/conversas/atual', to: 'guide_conversas#atual'
            get 'guide/conversas/da_automacao/:automacao_id', to: 'guide_conversas#da_automacao'
            get 'guide/conversas/:id', to: 'guide_conversas#show'
            delete 'guide/conversas/:id', to: 'guide_conversas#destroy'
            # #3158 (B8b) — a revisão de conversas em lote: o andamento e "ler as que faltam".
            get 'guide/revisoes/:id', to: 'guide_revisoes#show'
            post 'guide/revisoes/:id/continuar', to: 'guide_revisoes#continuar'
            # #4086 — a conversa por voz: abrir, dar sinal de vida e encerrar.
            post 'guide/voz', to: 'guide_voz#create'
            patch 'guide/voz/:id', to: 'guide_voz#update'
            delete 'guide/voz/:id', to: 'guide_voz#destroy'
            # #933 — o que o Guia lembra: o painel "O que eu sei".
            resources :guide_memorias, only: [:index, :update, :destroy] do
              post :desfazer, on: :collection
            end
            # #935 — o Guia volta sozinho: as vigias ("me avisa se…") e os avisos de cada pessoa.
            resources :vigias, only: [:index, :show, :create, :update, :destroy]
            # #2414 F5 — a Automação livre pelo editor: o catálogo de passos, as automações, ligar, desligar, o histórico
            # e o ensaio (#2498: o da coleção é o da automação ainda não salva).
            resources :automacoes, only: [:index, :show, :create, :update] do
              get :passos, on: :collection
              post :ensaio, on: :collection, action: :ensaio_novo
              # #2500 C2: o "Testar este passo" e os custos da IA.
              post :testar_passo, on: :collection, to: 'automacoes_ia#testar_passo'
              get :custos, on: :collection, to: 'automacoes_ia#custos'
              # G15: as agentes de IA do passo "Passar para a agente de IA".
              get :agentes_de_ia, on: :collection, to: 'automacoes_ia#agentes_de_ia'
              # #2932/#2934: quantos entrariam no "para cada", o teste e as consultas prontas do "buscar em outro sistema".
              post :contar_lista, on: :collection, to: 'automacoes_passos_novos#contar_lista'
              post :testar_consulta, on: :collection, to: 'automacoes_passos_novos#testar_consulta'
              get :consultas_prontas, on: :collection, to: 'automacoes_passos_novos#consultas_prontas'
              member do
                post :ligar
                post :desligar
                get :historico
                post :ensaio
                get :custos, to: 'automacoes_ia#custos_da_automacao'
                # G13 (#2670): o segredo da assinatura do passo "webhook", só para o administrador.
                get :segredo_do_webhook, to: 'automacoes_webhook#segredo'
                post :trocar_segredo_do_webhook, to: 'automacoes_webhook#trocar_segredo'
                # #3099: as duas versões da mensagem (o resultado de cada passo e a versão que fica).
                get :duas_versoes, to: 'automacoes_duas_versoes#duas_versoes'
                post 'duas_versoes/vencedora', to: 'automacoes_duas_versoes#escolher_versao', as: :escolher_versao
              end
            end
            # #2931 — os pedidos do passo "Pedir aprovação", do lado de quem aprova.
            resources :aprovacoes, only: [:index, :show] do
              post :responder, on: :member
            end
            resources :avisos, only: [:index, :update]
            # #943 — o que o Guia deixou sem desfazer. Fora de `guide/`, de propósito: é a leitura da vigia padrão.
            get 'pendencias_do_guia', to: 'pendencias_do_guia#index'
            # #936 — tarefas longas do Guia: o andamento e os controles. Fora de `guide/`, de propósito: entram
            # no catálogo do próprio Guia (ler o andamento, pausar, cancelar, desfazer).
            resources :tarefas, only: [:index, :show] do
              member do
                post :comecar
                post :seguir
                post :pausar
                post :retomar
                post :cancelar
                post :desfazer
              end
            end
            # #858 — Decisor: a pergunta que a automação faz sobre a conversa antes de seguir.
            resources :decisores, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :teste
                post :exemplos
                get :decisoes
              end
            end
            post 'decisoes/:id/resolver', to: 'decisoes#resolver'
            resource :invite_connection, only: [:show] do
              get ':inbox_id/connection', action: :connection
              post ':inbox_id/reconnect', action: :reconnect
              post ':inbox_id/request_code', action: :request_code
            end
            # V2.3 — "Copiloto Autonom.ia" chat widget: list selectable internal/both agents + chat.
            get  'conversations/:conversation_id/copilot/agents', to: 'conversation_copilot#agents'
            post 'conversations/:conversation_id/copilot/chat',   to: 'conversation_copilot#chat'
            scope :financial, controller: :financial do
              get :subscription
              get :billing_preview
              get :invoices
              get :payments
            end
            # Módulo Cotação (Insurance): gate ENV+conta + administrador em todo endpoint.
            namespace :insurance do
              resource :connection, only: [:show, :create, :destroy], controller: :connection do
                post :reconnect
                post :scan
              end
              # O Agente de Cotação da conta. `show` responde se já existe (a tela decide entre
              # criar e abrir); `create` o monta pronto, com o especialista e as instruções.
              resource :quote_agent, only: [:show, :create, :update], controller: :quote_agent
              # #3719 PR 3c: a cobrança do Agente de Cotação (faixa, aceite e parada) e o "Quero testar grátis" da oferta.
              resource :plano, only: [:show], controller: :plano do
                post :aceitar
                post :parar
                get :historico
              end
              resource :oferta, only: [:show], controller: :oferta do
                post :comecar
              end
              # A MEDIDA (entrega 7): quantas cotações e quantas SEGURADORAS foram acionadas no
              # período. Leitura, nunca freio — quem decide volume é a corretora que paga.
              resource :measurement, only: [:show], controller: :measurement
            end
            namespace :prospecting do
              # #3912 PR 2: a oferta da Prospecção (o preço e o "Quero testar grátis"), só para quem administra.
              resource :oferta, only: [:show], controller: :oferta do
                post :comecar
              end
              # #3912 PR 3: a faixa e a janela da cobrança da Prospecção (aceitar e parar, só quem administra).
              resource :plano, only: [:show], controller: :plano do
                post :aceitar
                post :parar
                get :historico
              end
              resources :searches, only: [:index, :show, :create, :update, :destroy] do
                get :location_suggestions, on: :collection
                get :location_details, on: :collection
                # Pedido em uma frase (#2696): a IA da conta preenche os campos; não cria a busca.
                post :interpret, on: :collection, controller: :search_interpretations, action: :create
                get :export, on: :member
              end
              resources :leads, only: [:index, :show, :update] do
                post :contact, on: :member, action: :create_contact
                post :crm_card, on: :member, action: :create_crm_card
                post :whatsapp_verification, on: :member, action: :verify_whatsapp
                post :enrichment, on: :member, action: :enrich
                post :research, on: :member
                post :adopt_owner, on: :member
                post :consent_refusal, on: :member, controller: :lead_consent_refusals, action: :create
                delete :consent_refusal, on: :member, controller: :lead_consent_refusals, action: :destroy
                # "Depois" da fila Para chamar (#2697): some da fila de quem pediu até amanhã; o DELETE é o "Desfazer".
                post :queue_postponement, on: :member, controller: :lead_queue_postponements, action: :create
                delete :queue_postponement, on: :member, controller: :lead_queue_postponements, action: :destroy
                post :crm_cards, on: :collection, action: :create_crm_cards
                get :crm_owners, on: :collection, controller: :crm_owners, action: :index
                post :discard, on: :collection, controller: :lead_batches, action: :discard
                post :contacts, on: :collection, controller: :lead_batches, action: :contacts
                post :audience, on: :collection, controller: :lead_audiences, action: :create
                # Em quais listas a empresa está, para a gaveta (#2775, F6).
                get :audiences, on: :member, controller: :lead_audiences, action: :index
              end
              # "Suas listas" (#2775, F6): os Públicos criados pela Prospecção; pôr, tirar, devolver e copiar.
              resources :audiences, only: [:index, :show] do
                member do
                  post :leads, action: :add_leads
                  delete :members, action: :remove_members
                  post :members, action: :restore_members
                  post :copy
                end
              end
              resources :lists, only: [:index, :show, :create] do
                post 'leads', on: :member, action: :add_lead
                delete 'leads/:lead_id', on: :member, action: :remove_lead
                get :export, on: :member
              end
              resource :settings, only: [:show, :update]
              # Jogadas salvas (#732): a lista vai no payload das configurações.
              resources :saved_presets, only: [:create, :update, :destroy]
            end
          end
          # Identidade visual (#1076): kits de marca da conta e importação a partir do site.
          resources :brand_kits, only: [:index, :show, :create, :update, :destroy] do
            post :set_default, on: :member
            post :restore, on: :member
          end
          resources :brand_kit_imports, only: [:create, :show]
          # Browser errors written to our own log (#1841), no external service.
          resources :client_errors, only: [:create]
          namespace :email_campaigns do
            post 'maintenance/backfills', to: 'maintenance#create'
            get 'maintenance/backfills/:id', to: 'maintenance#show'
            post 'maintenance/backfills/:id/retry', to: 'maintenance#retry'
            resource :reputation, only: [:show] do
              get :history
              post :provider_release
              post :reevaluate
              post :override
            end
            resources :sender_identities, only: [:index, :create, :show, :destroy] do
              member do
                post :verify
                post :dns_check
              end
            end
            # Listas de e-mail (G52, #2760): o público "lista X" da campanha e do passo da Automação livre.
            resources :lists, only: [:index, :create, :update, :destroy]
            resources :campaigns, only: [:index, :create, :show, :update, :destroy] do
              member do
                post :send_now
                post :schedule
                post :pause
                post :resume
                post :cancel
                post :duplicate
                post :reevaluate
                post :recheck
                post :resolve_video, to: 'videos#resolve'
              end
              resources :recipients, only: [:index, :create] do
                post :retry_import, on: :collection
              end
            end
            get  'campaigns/:id/placeholders', to: 'template_tools#placeholders'
            get  'campaigns/:id/validate',     to: 'template_tools#validate'
            post 'campaigns/:id/test_send',    to: 'test_sends#create'
            post 'campaigns/:id/assets',       to: 'assets#create'
            post 'ai/generate',                to: 'ai#generate'
            post 'ai/rewrite',                 to: 'ai#rewrite'
            get  'ai/campaigns/:id/status',    to: 'ai#status'
            delete 'ai/campaigns/:id/adjustment', to: 'ai#discard_adjustment'
            post 'ai/campaigns/:id/adjustment/apply', to: 'ai#apply_adjustment'
            post 'ai/campaigns/:id/adjustment/undo', to: 'ai#undo_adjustment'
            resources :templates, only: [:index, :show, :create, :destroy]
            # Importar modelo (#1099): colar/arquivo/endereço → job → acompanhar → corrigir → salvar em "Meus modelos".
            resources :template_imports, only: [:index, :create, :show] do
              member do
                post :save
                post :fix
                post :rebuild
              end
            end
            resources :reports, only: [:index, :show] do
              member do
                get :clicks
                get :timeline
                get :recipients
                get :export
                get :import_issues
                get 'import_issues/export', action: :export_import_issues
              end
            end
          end
          resources :dashboard_apps, only: [:index, :show, :create, :update, :destroy]
          namespace :channels do
            resource :twilio_channel, only: [:create]
          end
          resources :conversations, only: [:index, :create, :show, :update, :destroy] do
            collection do
              get :meta
              get :search
              get :unread_counts, to: 'conversations/unread_counts#index'
              post :filter
            end
            scope module: :conversations do
              resources :campaign_history, only: [:index] if ChatwootApp.enterprise?
              resources :messages, only: [:index, :create, :destroy, :update] do
                post :auto_translate, on: :collection if ChatwootApp.enterprise?
                member do
                  post :translate
                  post :retry
                  post :reaction, to: 'message_reactions#create' # fork chat#1709: reagir pela caixa WAHA
                  patch :content, to: 'message_edits#update' # fork chat#1709: editar pela caixa WAHA
                end
              end
              resource :contact_info_request, only: [:show, :create]
              resources :assignments, only: [:create]
              resource :passar_para, only: [:show, :create], controller: 'passar_para'
              resource :pessoas_do_grupo, only: [:show], controller: 'pessoas_do_grupo' # #3329: marcar com @ em grupo do WhatsApp
              # #4148: por que o agente passou a pergunta sobre o seguro, e o botão que resolve.
              resource :seguro_com_a_equipe, only: [:show, :create], controller: 'seguro_com_a_equipe' do
                post :clientes
                get :arquivos
              end
              resource :busca, only: [:show], controller: 'busca' # #3408: a lupa da conversa (buscar mensagens)
              resources :labels, only: [:create, :index]
              patch 'labels/alterar', to: 'alterar_etiquetas#update', as: :alterar_etiquetas # fork chat#2202: pôr/tirar uma a uma
              resource :participants, only: [:show, :create, :update, :destroy]
              resource :fixar, only: [:create, :destroy], controller: 'fixar' # fork chat#3363: no topo da lista da pessoa
              resource :direct_uploads, only: [:create]
              resource :draft_messages, only: [:show, :update, :destroy]
              # #2215: o comentário do Instagram de onde a conversa nasceu, e as ações nele.
              resource :comentario, only: [:show, :destroy], controller: 'comentario' do
                post :responder
                post :esconder
              end
              resource :suggestions, only: [] do
                get :labels
                get :priority
              end
            end
            member do
              post :mute
              post :unmute
              post :transcript
              post :toggle_status
              post :toggle_priority
              post :toggle_typing_status
              post :update_last_seen
              post :unread
              post :custom_attributes
              post :destroy_custom_attributes
              get :attachments
              get :inbox_assistant
              get :reporting_events if ChatwootApp.enterprise?
            end
          end

          # #2211: a busca dentro da lista de conversas (SearchService::BuscaDaLista).
          resource :busca_da_lista, only: [:show], controller: :busca_da_lista
          # #3363: as conversas que a pessoa fixou no topo da lista.
          resources :conversas_fixadas, only: [:index]
          resources :search, only: [:index] do
            collection do
              get :conversations
              get :messages
              get :contacts
              get :articles
            end
          end

          resources :companies, only: [:index, :show, :create, :update, :destroy] do
            collection do
              get :summary
              get :search
            end
            member do
              post :destroy_custom_attributes
              delete :avatar
            end
            scope module: :companies do
              resources :contacts, only: [:index, :create, :destroy] do
                collection do
                  get :search
                end
              end
              resources :media, only: [:index, :show] do
                collection { get :contacts }
                member { get :preview }
              end
              resources :conversations, only: [:index] do
                collection do
                  post :filter
                end
              end
              resources :notes, only: [:index]
              resource :enrichment, only: [:create] if ChatwootApp.enterprise?
            end
          end
          resources :contacts, only: [:index, :show, :update, :create, :destroy] do
            collection do
              get :summary
              get :active
              get :search
              post :filter
              post :import
              post :export
            end
            member do
              get :contactable_inboxes
              post :destroy_custom_attributes
              delete :avatar
            end
            scope module: :contacts do
              resources :conversations, only: [:index]
              resources :contact_inboxes, only: [:create]
              resources :labels, only: [:create, :index]
              patch 'labels/alterar', to: 'alterar_etiquetas#update', as: :alterar_etiquetas # fork chat#2461: pôr/tirar uma a uma
              resources :notes
              resource :opt_out, only: [:create, :destroy]
              resource :customer, only: [:create, :destroy]
              resource :nome_no_whatsapp, only: [:create, :update, :destroy], controller: 'nome_no_whatsapp' # fork chat#4260
              if ChatwootApp.enterprise?
                resources :media, only: [:index, :show] do
                  member { get :preview }
                end
              end
              get :attachments, to: 'attachments#index'
              post :call, on: :member, to: 'calls#create' if ChatwootApp.enterprise?
            end
          end
          resources :data_exports, only: [:index, :show, :create] do
            member do
              get :download
              post :rerun
            end
          end
          resources :data_imports, only: [:index, :show, :create] do
            collection do
              post :validate_source
            end
            member do
              post :start
              post :retry, action: :retry_import
              post :abandon
              get :error_logs
              get :skip_logs
              get :rejected_rows
            end
          end
          resources :csat_survey_responses, only: [:index] do
            collection do
              get :metrics
              get :download
            end
            member do
              patch :update if ChatwootApp.enterprise?
            end
          end
          resources :applied_slas, only: [:index] do
            collection do
              get :metrics
              get :download
            end
          end
          resources :reporting_events, only: [:index] if ChatwootApp.enterprise?

          if ChatwootApp.enterprise?
            # #3890: ouvir uma ligação em andamento (a faixa "Em ligação agora" e o pedido de escuta).
            resources :calls, only: [:index] do
              member { post :escuta }
              collection { get :agora }
            end
            resources :whatsapp_calls, only: [:show] do
              member do
                post :accept
                post :reject
                post :dismiss
                post :terminate
                post :upload_recording
              end
              collection do
                post :initiate
              end
            end
            # #3502: ligação de voz da caixa WAHA atendida pelo painel.
            resources :waha_calls, only: [:create] do
              member do
                post :accept
                post :reject
                post :terminate
                post :audio_token
                post :agente
                post :segurar_agente
                post :resumir
                # #3512: espera com música e passar a ligação para um colega.
                post :hold
                post :resume
                get :colegas
                post :passagem
                post 'passagem/aceitar', action: :aceitar_passagem
                post 'passagem/recusar', action: :recusar_passagem
                post 'passagem/cancelar', action: :cancelar_passagem
                post 'passagem/conectou', action: :passagem_conectou
                post 'passagem/concluir', action: :concluir_passagem
                # #3530: a agente de IA não pôde atender; quem está na conversa avisa o administrador.
                post :avisar_admin
              end
              collection do
                get :ativa
                get :chave
                patch :chave, action: :mudar_chave
                get :musica
                put :musica, action: :trocar_musica
                delete :musica, action: :apagar_musica
                # #3509: ligar para o cliente. #3564: cancelar antes de o servidor ligar.
                get :destino
                post :desistir
                patch :limite, action: :mudar_limite
              end
            end
          end

          namespace :relationships do
            resource :configuration, only: [:show, :update], controller: 'configurations'
            patch ':entity/:id/values', to: 'values#update'
          end
          # #3100 — o cartão fidelidade da conta: ler, criar ou mudar (PUT), pausar ou ligar de novo (PATCH) e os números.
          namespace :fidelidade do
            get :programa, to: 'programa#show'
            put :programa, to: 'programa#update'
            patch :programa, to: 'programa#ligar'
            get :resumo, to: 'resumo#show'
            # O relatório, criar, pausar e ligar os cupons; conferir o código que o cliente mostrou; marcar como usado.
            resources :cupons, only: [:index, :create, :update] do
              post :conferir, on: :collection
            end
            post 'cupom_codigos/:id/usar', to: 'cupom_codigos#usar', as: :usar_cupom_codigo
          end
          # #2894 — leituras da Lista nova de Relacionamentos (de todas as contas desde a E9, #2902). Empresa é do Enterprise.
          namespace :relacionamentos do
            # #2895 — as leituras da ficha (show e as de `member`), cada uma no formato que a tela lê.
            resources :pessoas, only: [:index, :show] do
              collection do
                get :contagens
                get :todas
                # #3062 — "Baixar planilha": a consulta da tela vai por e-mail (Account::ContactsExportJob).
                post :exportar
              end
              member do
                get :conversas
                get :cards
                get :notas
                get :arquivos
                get :origem
                # #3097 — o resumo das compras da pessoa (os cards ganhos nos funis de Vender).
                get :compras
              end
              # #3100 — o cartão fidelidade da pessoa: ler, o histórico por página, dar o prêmio e o ajuste à mão.
              resource :fidelidade, only: [:show], controller: 'fidelidade' do
                get :movimentos
                post :premios
                post :ajustes
              end
            end
            # #3097 — as faixas dos grupos de compra da conta: ler e, o administrador, ajustar.
            get :grupos_de_compra, to: 'grupos_de_compra#show'
            patch :grupos_de_compra, to: 'grupos_de_compra#update'
            if ChatwootApp.enterprise?
              resources :empresas, only: [:index, :show] do
                get :contagens, on: :collection
                member do
                  get :pessoas
                  get :conversas
                  get :cards
                end
              end
            end
            get :resumo, to: 'resumo#show'
            get :opcoes_de_filtro, to: 'opcoes_de_filtro#show'
            # As ações em grupo da lista: os funis com as etapas, criar cards, etiquetar e apagar as pessoas marcadas.
            get :funis, to: 'funis#index'
            post :cards, to: 'cards#create'
            # #4144 — "Criar campanha" do grupo: as pessoas viram um Público de Campanhas.
            post :publico, to: 'publico#create'
            post :etiqueta, to: 'etiqueta#create'
            # #3062 — "Tirar etiquetas" das pessoas marcadas.
            post 'etiqueta/tirar', to: 'etiqueta#tirar'
            post :apagar, to: 'apagar#create'
            # #2896 — Trazer minha lista: enviar e ler a planilha, responder às perguntas, trocar o destino de uma coluna,
            # consertar ou deixar de fora uma linha, trazer, as listas já trazidas, o andamento de uma e o desfazer de
            # uma lista gravada, com a prévia do que ele faria.
            namespace :trazer do
              resources :leituras, only: [:create, :show] do
                patch :respostas, on: :member
                post :trazer, on: :member
                resources :colunas, only: [:update], param: :indice
                resources :linhas, only: [:update], param: :linha do
                  post :deixar_de_fora, on: :member
                  post :reabrir, on: :member
                end
              end
              resources :listas, only: [:index] do
                get :andamento, on: :member
                get :previa_do_desfazer, on: :member
                post :desfazer, on: :member
              end
              # #2899 (E6.3) — Trazer por PDFs: enviar os PDFs, conferir o lote (escrever o que faltou, confirmar ou
              # recusar o contato, deixar um PDF de fora), trazer, o andamento, os lotes já enviados e o desfazer.
              # #2900 (E7) — Trazer pelo Agger: começar a busca e "Buscar novos seguros todo dia". A busca é uma leitura:
              # acompanhar, conferir, trazer, buscar de novo (`de_novo`), o histórico (`?origem=conector`) e o desfazer são
              # as rotas das leituras.
              namespace :seguros do
                post :busca, to: 'buscas#create'
                get :busca_diaria, to: 'buscas#busca_diaria'
                put :busca_diaria, to: 'buscas#mudar_busca_diaria'
                resources :leituras, only: [:index, :show, :create] do
                  member do
                    post :trazer
                    get :andamento
                    get :previa_do_desfazer
                    post :desfazer
                    post :de_novo
                  end
                  resources :itens, only: [:update]
                end
              end
            end
            # #2897 — carteira de seguros (só em conta de seguros, Carteira::Acesso; 404 fora dela): a aba
            # Seguros, a gaveta de um seguro com as escritas dela e o PDF, e os seguros da ficha da pessoa e da empresa.
            # #2898 (E5.3) — "Apólice nova" feita à mão, a partir do seguro que ela renovou.
            post 'seguros', to: 'seguros/apolices_novas#create'
            # #2899 (E6.5) — apagar só o seguro de outra corretora (o "Desfazer" e o "Apagar este seguro" da gaveta).
            resources :seguros, only: [:index, :show, :update, :destroy] do
              collection do
                get :todos
                get :contagens
                get :resumo
                get :opcoes_de_filtro
                # O selo de seguro das pessoas da página da lista de pessoas (`pessoa_ids[]`).
                get :resumo_por_dono, to: 'seguros/resumo_por_dono#show'
                # #2898 (E5.1) — "Ajustar renovações": onde ficam as renovações da conta (funil, etapa, dias, mensagens).
                get :renovacoes, to: 'seguros/renovacoes#show'
                put :renovacoes, to: 'seguros/renovacoes#update'
                # #2898 (E5.4) — os resultados das renovações: venceram, renovaram e por que não, por período.
                get :resultados, to: 'seguros/resultados#show'
                # #2901 (E8) — o consumo de cotações do mês no cartão da cotação da renovação (só contagens).
                get :cotacoes, to: 'seguros/cotacoes#show'
              end
              member do
                get :historia
                post :cancelar
                post :voltar_a_ativo
                get :pdf, to: 'seguros/pdf#show'
                post :pdf, to: 'seguros/pdf#create'
                delete :pdf, to: 'seguros/pdf#destroy'
                # #2899 (E6.2) — anexar o PDF e ver o que mudou: ler o arquivo e perguntar pela leitura. Guardar com os
                # campos escolhidos é o POST :pdf, com `leituraId` e `usar`.
                post 'pdf/leitura', to: 'seguros/pdf_leituras#create'
                get 'pdf/leitura/:leitura_id', to: 'seguros/pdf_leituras#show'
                # #4066 — o PDF diferente do cadastro: usar o do PDF, manter, dizer que é deste seguro ou guardar a apólice nova.
                post 'pdf/conferencia', to: 'seguros/pdf_conferencias#create'
                delete 'pdf/conferencia', to: 'seguros/pdf_conferencias#destroy'
                # #2899 (E6.6) — seu seguro em palavras simples: o texto e por onde ele sai, escrever, guardar e mandar.
                get :palavras, to: 'seguros/palavras#show'
                put :palavras, to: 'seguros/palavras#update'
                post 'palavras/escrever', to: 'seguros/palavras#escrever'
                post 'palavras/enviar', to: 'seguros/palavras#enviar'
                # #2898 (E5.3) — como terminou a renovação: fecham ou reabrem o card de renovação do seguro.
                post :renovou, to: 'seguros/desfechos#renovou'
                post :nao_renovou, to: 'seguros/desfechos#nao_renovou'
                post :desfazer_desfecho, to: 'seguros/desfechos#desfazer'
                # #2901 (E8) — "Enviar" a proposta de renovação pelo card (modo `pessoa`: nada sai antes do clique).
                post :enviar_proposta, to: 'seguros/propostas#create'
              end
            end
            get 'pessoas/:id/seguros', to: 'pessoas/seguros#index'
            # #4145 — "Mandar seguros para o cliente": como está o link da página dele, mandar e cancelar.
            get 'pessoas/:id/meus_seguros', to: 'pessoas/meus_seguros#show'
            post 'pessoas/:id/meus_seguros', to: 'pessoas/meus_seguros#create'
            delete 'pessoas/:id/meus_seguros', to: 'pessoas/meus_seguros#destroy'
            # #2899 (E6.5) — o seguro de outra corretora vira lembrete: os PDFs das conversas, ler, a leitura e guardar.
            get 'pessoas/:id/seguros_de_fora/arquivos', to: 'pessoas/seguros_de_fora#arquivos'
            post 'pessoas/:id/seguros_de_fora/leitura', to: 'pessoas/seguros_de_fora#ler'
            get 'pessoas/:id/seguros_de_fora/leitura/:leitura_id', to: 'pessoas/seguros_de_fora#leitura'
            post 'pessoas/:id/seguros_de_fora', to: 'pessoas/seguros_de_fora#create'
            get 'empresas/:id/seguros', to: 'empresas/seguros#index' if ChatwootApp.enterprise?
          end
          resources :custom_attribute_definitions, only: [:index, :show, :create, :update, :destroy]
          resources :custom_filters, only: [:index, :show, :create, :update, :destroy]
          resource :branded_email_layout, only: [:show, :update]
          resources :inboxes, only: [:index, :show, :create, :update, :destroy] do
            get :assignable_agents, on: :member
            get :campaigns, on: :member
            get :agent_bot, on: :member
            get :message_templates, on: :member
            post :set_agent_bot, on: :member
            delete :avatar, on: :member
            post :sync_templates, on: :member
            put :whatsapp_business_management_token, on: :member
            get :health, on: :member
            post :register_webhook, on: :member
            post :reset_secret, on: :member
            post :rotate_hmac_token, on: :member
            post :enable_whatsapp_api_campaigns, on: :member
            delete :disable_whatsapp_api_campaigns, on: :member
            resources :whatsapp_api_message_templates, only: [:index, :create, :update, :destroy]
            if ChatwootApp.enterprise?
              resource :conference, only: %i[create destroy], controller: 'conference' do
                get :token, on: :member
                post :dismiss, on: :member
                patch :hold, on: :member
              end
              post :enable_whatsapp_calling, on: :member
              post :disable_whatsapp_calling, on: :member
              post :set_inbound_calls, on: :member
              post :set_call_recording, on: :member
              post :set_whatsapp_callback_permission, on: :member
              resources :call_announcements, only: [:update], param: :kind, controller: 'inboxes/call_announcements'
              resource :call_routing, only: [:update], controller: 'inboxes/call_routings'
              resource :whatsapp_call_hours, only: [:show, :update], controller: 'inboxes/whatsapp_call_hours'
            end

            resource :csat_template, only: [:show, :create], controller: 'inbox_csat_templates' do
              post :analyze, on: :collection
            end
          end

          resources :inbox_members, only: [:create, :show], param: :inbox_id do
            collection do
              delete :destroy
              patch :update
            end
          end
          resources :waha_inboxes, only: [:create], param: :inbox_id do
            member do
              get :connection
              get :status
              post :reconnect
              post :request_code
              # #3326: trazer as conversas do período desconectado. As duas últimas são do conector.
              get :trazida, to: 'waha_trazidas#show'
              post :trazida, to: 'waha_trazidas#create'
              post 'trazida/continuar', to: 'waha_trazidas#continuar'
              post 'trazidas/:id/mensagens', to: 'waha_trazidas_do_conector#mensagens'
              post 'trazidas/:id/fim', to: 'waha_trazidas_do_conector#fim'
            end
          end
          # #3326: o membro da caixa reconecta o WhatsApp dela.
          resources :waha_member_connections, only: [], param: :inbox_id do
            member do
              get :connection
              post :reconnect
              post :request_code
            end
          end
          resources :whatsapp_hybrid_connections, only: [:show, :update, :destroy], param: :inbox_id do
            member do
              post :connect, action: :create
              post :request_code
              post :reconnect
              post :pause
              post :resume
            end
          end
          resources :labels, only: [:index, :show, :create, :update, :destroy]
          # Nome livre das etiquetas (#1823, F1a): controller e tabela do fork, um nome por etiqueta.
          resources :nomes_de_etiquetas, only: [:index, :update, :destroy], param: :label_id

          resources :notifications, only: [:index, :update, :destroy] do
            collection do
              post :read_all
              get :unread_count
              post :destroy_all
            end
            member do
              post :snooze
              post :unread
            end
          end
          resource :notification_settings, only: [:show, :update]

          resources :teams do
            resources :team_members, only: [:index, :create] do
              collection do
                delete :destroy
                patch :update
              end
            end
          end

          # Assignment V2 Routes
          resources :assignment_policies do
            resources :inboxes, only: [:index, :create, :destroy], module: :assignment_policies
          end

          resources :inboxes, only: [] do
            resource :assignment_policy, only: [:show, :create, :destroy], module: :inboxes
            # #3930: a tela de conectar o site pede e consulta se o código do chat está na página.
            resource :conferencia_do_site, only: [:show, :create], module: :inboxes, controller: 'conferencia_do_site'
            # Modelos do WhatsApp oficial (#1330): API do fork, controller e policy próprios.
            resources :whatsapp_templates, only: [:index, :create, :update, :destroy], module: :inboxes do
              member do
                get :usage
              end
              post :media, on: :collection
              get 'media/:conversion_id', action: :media_status, on: :collection, as: :media_status
            end
            # Catálogo de produtos da WABA da caixa para a Nova campanha (#1418): só leitura, controller do fork.
            resource :whatsapp_catalog, only: [:show], module: :inboxes do
              get :products
            end
            # Modelo de produto e carrossel pela conversa (#1716): para quem atende a caixa, sem a tela de Modelos.
            resource :whatsapp_conversation_assets, only: [], module: :inboxes do
              get :catalog
              get :products
              get :template
              post :media
            end
          end
          # Tela de Modelos do WhatsApp (#1332): as caixas que têm modelos e o preço por envio.
          resources :whatsapp_template_inboxes, only: [:index]
          resources :whatsapp_message_prices, only: [:index]
          # Criar com IA e Melhorar com IA na tela de Modelos (#1333): opções de texto, nada é salvo.
          resources :whatsapp_template_suggestions, only: [:create]
          # Autorização do dono para o sistema criar modelos (#1586): estado, ligar e desligar.
          resource :whatsapp_template_consent, only: [:show, :create]

          namespace :twitter do
            resource :authorization, only: [:create]
          end

          namespace :microsoft do
            resource :authorization, only: [:create]
          end

          namespace :google do
            resource :authorization, only: [:create]
          end

          # Cadastro POR CONTA das credenciais do app OAuth de e-mail (Azure/Google).
          resources :email_oauth_apps, only: [:show, :update, :destroy], param: :provider
          # #3793 (PR 4): o provedor do e-mail, descoberto pelo endereço.
          resource :email_descoberta, only: [:show], controller: 'email_descobertas'


          namespace :instagram do
            resource :authorization, only: [:create]
            get 'testers/configuration', to: 'testers#configuration'
            get 'testers/search', to: 'testers#search'
            post 'testers/status', to: 'testers#status'
            post 'testers/invite', to: 'testers#invite'
            get 'testers/operations/:id', to: 'testers#operation'
            # Fork (upgrade 4.20.1, #3120): upstream Unified Login connections (#16645) stay unrouted; the fork login (#2406) is live.
          end

          namespace :tiktok do
            resource :authorization, only: [:create]
          end

          namespace :notion do
            resource :authorization, only: [:create]
          end

          namespace :whatsapp do
            resource :authorization, only: [:create]
            post 'manual/preview', to: 'manual_setup#preview'
            post 'manual/connect', to: 'manual_setup#connect'
            get 'manual/:inbox_id/webhook_status', to: 'manual_setup#webhook_status'
            post 'manual/:inbox_id/setup_webhook', to: 'manual_setup#setup_webhook'
          end

          resources :webhooks, only: [:index, :create, :update, :destroy]
          namespace :integrations do
            resource :stripe, controller: 'stripe', only: [:show, :destroy] do
              post :auth
              get :customer
            end
            resources :apps, only: [:index, :show]
            resources :hooks, only: [:show, :create, :update, :destroy] do
              member do
                post :process_event
              end
            end
            resource :slack, only: [:create, :update, :destroy], controller: 'slack' do
              member do
                get :list_all_channels
              end
            end
            resource :dyte, controller: 'dyte', only: [] do
              collection do
                post :create_a_meeting
                post :add_participant_to_meeting
              end
            end
            resource :shopify_storefront_widget, only: [:show, :update]
            resource :shopify_custom_app, controller: 'shopify_custom_apps', only: [:show, :create, :update, :destroy]
            resource :shopify, controller: 'shopify', only: [:destroy] do
              collection do
                post :auth
                post :complete_install
                get :orders
              end
            end
            resource :linear, controller: 'linear', only: [] do
              collection do
                delete :destroy
                get :teams
                get :team_entities
                post :create_issue
                post :link_issue
                post :unlink_issue
                get :search_issue
                get :linked_issues
              end
            end
            resource :notion, controller: 'notion', only: [] do
              collection do
                delete :destroy
              end
            end
          end
          resources :portals do
            member do
              patch :archive
              delete :logo
              delete :remove_locale
              post :send_instructions
              get :ssl_status
            end
            resources :categories do
              post :reorder, on: :collection
            end
            namespace :articles do
              resource :bulk_actions, only: [] do
                post :translate
                patch :update_status
                patch :update_category
                delete :delete_articles
              end
            end
            resources :articles do
              post :reorder, on: :collection
              get :preview_token, on: :member
            end
          end

          resources :upload, only: [:create]
        end
      end
      # end of account scoped api routes
      # ----------------------------------

      namespace :integrations do
        resources :webhooks, only: [:create]
      end

      # Frontend API endpoint to trigger SAML authentication flow
      post 'auth/saml_login', to: 'auth#saml_login'

      resource :profile, only: [:show, :update] do
        delete :avatar, on: :collection
        member do
          post :availability
          post :ausencia
          post :auto_offline
          post :work_preferences
          put :set_active_account
          post :resend_confirmation
          post :reset_access_token
        end

        # MFA routes
        scope module: 'profile' do
          resource :mfa, controller: 'mfa', only: [:show, :create, :destroy] do
            post :verify
            post :backup_codes
          end
          resources :sessions, only: [:index, :destroy]
          resource :trusted_devices, only: [:destroy]
        end
      end

      resource :notification_subscriptions, only: [:create, :destroy]

      namespace :widget do
        resource :direct_uploads, only: [:create]
        resource :config, only: [:create]
        resources :campaigns, only: [:index]
        resources :events, only: [:create]
        resources :messages, only: [:index, :create, :update]
        resources :conversations, only: [:index, :create] do
          collection do
            post :destroy_custom_attributes
            post :set_custom_attributes
            post :update_last_seen
            post :toggle_typing
            post :transcript
            get  :toggle_status
          end
        end
        resource :contact, only: [:show, :update] do
          collection do
            post :destroy_custom_attributes
            patch :set_user
          end
        end
        resources :inbox_members, only: [:index]
        resources :labels, only: [:create, :destroy]
        namespace :integrations do
          resource :dyte, controller: 'dyte', only: [] do
            collection do
              post :add_participant_to_meeting
            end
          end
        end
      end
    end

    namespace :v2 do
      resources :accounts, only: [:create] do
        scope module: :accounts do
          resources :summary_reports, only: [] do
            collection do
              get :agent
              get :team
              get :inbox
              get :label
              get :channel
            end
          end
          resources :reports, only: [:index] do
            collection do
              get :summary
              get :bot_summary
              get :agents
              get :inboxes
              get :labels
              get :teams
              get :conversations
              get :conversations_summary
              get :conversation_traffic
              get :drilldown
              get :bot_metrics
              get :inbox_label_matrix
              get :first_response_time_distribution
              get :outgoing_messages_count
            end
          end
          resource :year_in_review, only: [:show]
          resources :live_reports, only: [] do
            collection do
              get :conversation_metrics
              get :grouped_conversation_metrics
            end
          end
        end
      end
    end
  end

  if ChatwootApp.enterprise?
    namespace :enterprise, defaults: { format: 'json' } do
      namespace :api do
        namespace :v1 do
          resources :accounts do
            member do
              post :reconnect_shopify, to: 'shopify#reconnect_shopify'
              get :billing_summary
              post :checkout
              post :subscription
              post :select_billing_currency
              get :limits
              post :toggle_deletion
              post :topup_checkout
              get :topup_options
              get :legal_compliance
            end
          end
        end
      end

      post 'webhooks/stripe', to: 'webhooks/stripe#process_payload'
      post 'webhooks/firecrawl', to: 'webhooks/firecrawl#process_payload'
    end
  end

  # ----------------------------------------------------------------------
  # Routes for platform APIs
  namespace :platform, defaults: { format: 'json' } do
    namespace :api do
      namespace :v1 do
        resources :users, only: [:create, :show, :update, :destroy] do
          member do
            get :login
            post :token
          end
        end
        resources :agent_bots, only: [:index, :create, :show, :update, :destroy] do
          delete :avatar, on: :member
        end
        resources :accounts, only: [:index, :create, :show, :update, :destroy] do
          resources :account_users, only: [:index, :create] do
            collection do
              delete :destroy
            end
          end
          resources :email_channel_migrations, only: [:create]
        end
      end
    end
  end

  # ----------------------------------------------------------------------
  # Routes for inbox APIs Exposed to contacts
  namespace :public, defaults: { format: 'json' } do
    namespace :api do
      namespace :v1 do
        resources :inboxes do
          scope module: :inboxes do
            resources :contacts, only: [:create, :show, :update] do
              resources :conversations, only: [:index, :create, :show] do
                member do
                  post :toggle_status
                  post :toggle_typing
                  post :update_last_seen
                end

                resources :messages, only: [:index, :create, :update]
              end
            end
          end
        end

        resources :csat_survey, only: [:show, :update]

        # Public booking (CRM S6) — unauthenticated. Authorized purely by the
        # opaque slug. slots=availability (declared first, more specific),
        # show=profile, create=book.
        get 'booking/:slug/slots', to: 'booking#slots'
        post 'booking/:slug/confirm', to: 'booking#confirm'
        get 'booking/:slug', to: 'booking#show'
        post 'booking/:slug', to: 'booking#create'
      end

      # Agendamento WhatsApp-first (#1187): link por cliente `/b/<code>` (#1190). Só o código opaco autoriza.
      namespace :v2 do
        get 'invites/:code', to: 'invites#show'
        post 'invites/:code/viewed', to: 'invites#viewed'
        # Gestão da reunião pelo mesmo link (#1192).
        post 'invites/:code/confirm', to: 'invites#confirm'
        post 'invites/:code/cancel', to: 'invites#cancel'
        post 'invites/:code/reschedule', to: 'invites#reschedule'
        post 'invites/:code/stop_notices', to: 'invites#stop_notices'
        # Página pública v2 (#1189): só o slug opaco (página ou link individual) autoriza; ICS com token no caminho.
        get 'booking/:slug/slots', to: 'booking#slots'
        get 'booking/:slug/next_slot', to: 'booking#next_slot'
        post 'booking/:slug/contact_request', to: 'booking#contact_request'
        get 'booking/:slug', to: 'booking#show'
        post 'booking/:slug', to: 'booking#create'
        get 'ics/:token', to: 'ics#show'
      end
    end
  end

  get 'hc/:slug', to: 'public/api/v1/portals#show'
  get 'hc/:slug/sitemap.xml', to: 'public/api/v1/portals#sitemap'
  get 'hc/:slug/:locale', to: 'public/api/v1/portals#show', as: :public_portal_locale
  get 'hc/:slug/:locale/search', to: 'public/api/v1/portals/search#index', as: :portal_search
  get 'hc/:slug/:locale/articles', to: 'public/api/v1/portals/articles#index', as: :public_portal_articles
  get 'hc/:slug/:locale/categories', to: 'public/api/v1/portals/categories#index'
  get 'hc/:slug/:locale/categories/:category_slug', to: 'public/api/v1/portals/categories#show', as: :public_portal_category
  get 'hc/:slug/:locale/categories/:category_slug/articles', to: 'public/api/v1/portals/articles#index'
  get 'hc/:slug/articles/:article_slug.png', to: 'public/api/v1/portals/articles#tracking_pixel'
  get 'hc/:slug/articles/:article_slug.md', to: 'public/api/v1/portals/articles#show_markdown', as: :public_portal_article_markdown,
                                            defaults: { format: :md }
  get 'hc/:slug/articles/:article_slug', to: 'public/api/v1/portals/articles#show', as: :public_portal_article

  # ----------------------------------------------------------------------
  # Used in mailer templates
  scope path: 'app', as: 'app' do
    resources :accounts, only: [:show] do
      resources :conversations, only: [:show]
    end
  end

  # ----------------------------------------------------------------------
  # Routes for channel integrations
  # #2200: o POST do webhook de Página passa pelo nosso controller (leadgen, feed, repasse); o GET de verificação fica na gem.
  # Upgrade 4.20.1 (#3120): o mount passa ao servidor do upstream (#16576), que recusa sem FB_APP_SECRET; o POST continua
  # no nosso controller, por isso esta rota vem antes do mount.
  post 'bot', to: 'webhooks/facebook_page#events'
  mount Integrations::Facebook::WebhookServer, at: 'bot'
  get 'webhooks/twitter', to: 'api/v1/webhooks#twitter_crc'
  post 'webhooks/twitter', to: 'api/v1/webhooks#twitter_events'
  # CRM 2-way calendar sync (S7-B) push receivers.
  post 'webhooks/crm_calendar/google', to: 'webhooks/crm_calendar#google'
  post 'webhooks/crm_calendar/microsoft', to: 'webhooks/crm_calendar#microsoft'
  post 'webhooks/line/:line_channel_id', to: 'webhooks/line#process_payload'
  post 'webhooks/telegram/:bot_token', to: 'webhooks/telegram#process_payload'
  post 'webhooks/sms/:phone_number', to: 'webhooks/sms#process_payload'
  get 'webhooks/whatsapp/:phone_number', to: 'webhooks/whatsapp#verify'
  post 'webhooks/whatsapp/:phone_number', to: 'webhooks/whatsapp#process_payload'
  post 'webhooks/whatsapp_hybrid/:public_id', to: 'webhooks/whatsapp_hybrid#create'
  # #3419: o estado das sessões das caixas WAHA comuns, com o motivo da queda (webhook global do motor).
  post 'webhooks/waha_status', to: 'webhooks/waha_status#create'
  get 'webhooks/instagram', to: 'webhooks/instagram#verify'
  post 'webhooks/instagram', to: 'webhooks/instagram#events'
  post 'webhooks/tiktok', to: 'webhooks/tiktok#events'
  post 'webhooks/shopify/accounts/:account_id', to: 'webhooks/shopify#events'
  post 'webhooks/stripe_app', to: 'webhooks/stripe_app#events'
  post 'webhooks/shopify', to: 'webhooks/shopify#events'

  # ----------------------------------------------------------------------
  # Email Campaign (Onda 3) PUBLIC endpoints — signed-token / SNS-signature protected; feature-gated
  # inside the controllers (EmailCampaigns::Config.enabled?). NOT behind the authenticated api scope.
  get 'email_campaigns/t/o/:token', to: 'email_campaigns/tracking#open', defaults: { format: 'gif' }, as: :email_campaign_track_open
  get 'email_campaigns/t/c/:token', to: 'email_campaigns/tracking#click', as: :email_campaign_track_click
  post 'email_campaigns/sns', to: 'email_campaigns/sns#create', as: :email_campaign_sns
  get 'email_campaigns/u/:token', to: 'email_campaigns/unsubscribe#show', as: :email_campaign_unsubscribe
  post 'email_campaigns/u/:token', to: 'email_campaigns/unsubscribe#create'

  namespace :twitter do
    resource :callback, only: [:show]
  end

  namespace :stripe do
    resource :callback, only: [:show]
  end
  namespace :linear do
    resource :callback, only: [:show]
  end

  namespace :shopify do
    get 'accounts/:account_id/callback', to: 'custom_callbacks#show'
    resource :callback, only: [:show]
  end

  namespace :twilio do
    resources :callback, only: [:create]
    resources :delivery_status, only: [:create]

    if ChatwootApp.enterprise?
      post 'voice/call/:phone', to: 'voice#call_twiml', as: :voice_call
      get 'voice/wait/:phone', to: 'voice#wait_twiml', as: :voice_wait
      get 'voice/resume/:phone', to: 'voice#resume_twiml', as: :voice_resume
      post 'voice/status/:phone', to: 'voice#status', as: :voice_status
      post 'voice/conference_status/:phone', to: 'voice#conference_status', as: :voice_conference_status
      post 'voice/recording_status/:phone', to: 'voice#recording_status', as: :voice_recording_status
    end
  end

  get 'microsoft/callback', to: 'microsoft/callbacks#show'
  get 'google/callback', to: 'google/callbacks#show'
  get 'instagram/callback', to: 'instagram/callbacks#show'
  post 'instagram/deauthorize', to: 'instagram/data_deletions#deauthorize'
  post 'instagram/data_deletion', to: 'instagram/data_deletions#create'
  get 'instagram/data_deletion_status', to: 'instagram/data_deletions#status'
  get 'tiktok/callback', to: 'tiktok/callbacks#show'
  get 'notion/callback', to: 'notion/callbacks#show'
  get 'captain/mcp/callback', to: 'captain/mcp_callbacks#show' if ChatwootApp.enterprise?
  # ----------------------------------------------------------------------
  # Routes for external service verifications
  get '.well-known/assetlinks.json' => 'android_app#assetlinks'
  get '.well-known/apple-app-site-association' => 'apple_app#site_association'
  get '.well-known/microsoft-identity-association.json' => 'microsoft#identity_association'
  get '.well-known/cf-custom-hostname-challenge/:id', to: 'custom_domains#verify'

  # ----------------------------------------------------------------------
  # OAuth 2.1 provider for third-party apps
  # None of these routes match until OAUTH_PROVIDER_ENABLED is set.
  constraints(->(_request) { GlobalConfig.get('OAUTH_PROVIDER_ENABLED')['OAUTH_PROVIDER_ENABLED'] }) do
    get '.well-known/oauth-authorization-server', to: 'oauth/metadata#show'
    post 'oauth/register', to: 'oauth/registrations#create'
    # The consent screen is a dashboard page, so send the browser there with the client's query.
    get 'oauth/authorize', to: redirect(status: 302) { |_params, request| "/app/oauth/authorize?#{request.query_string}" }
    use_doorkeeper do
      skip_controllers :authorizations, :applications, :authorized_applications, :token_info
    end

    namespace :api, defaults: { format: 'json' } do
      namespace :v1 do
        namespace :oauth do
          resource :authorization, only: [:create, :destroy] do
            get '/', action: :new
          end
        end
        namespace :profile do
          resources :oauth_applications, only: [:index, :destroy]
        end
      end
    end

    if ChatwootApp.enterprise?
      match 'mcp', to: 'mcp#handle', via: [:get, :post, :delete]
      get '.well-known/oauth-protected-resource(/mcp)', to: 'mcp/metadata#show'
    end
  end

  # ----------------------------------------------------------------------
  # Internal Monitoring Routes
  require 'sidekiq/web'
  require 'sidekiq/cron/web'

  devise_for :super_admins, path: 'super_admin', controllers: { sessions: 'super_admin/devise/sessions' },
                            skip: [:passwords, :registrations, :confirmations]
  devise_scope :super_admin do
    get 'super_admin/logout', to: 'super_admin/devise/sessions#destroy'
    namespace :super_admin do
      root to: 'dashboard#index'

      resource :instagram_automation, only: [:show, :create] do
        post :health, on: :collection
        post :reconnect, on: :collection
        post :browser, on: :collection
      end
      resource :app_config, only: [:show, :create]
      post 'app_config/test_typesafe', to: 'app_configs#test_typesafe', as: :test_typesafe_app_config
      # #3719, PR 5a: o preço por mês, os dias grátis e a oferta de cada agente cobrado.
      resource :precos_dos_agentes, only: [:show, :update]
      # #3719, PR 5b: quem paga cada agente no mês (com o CSV) e, na conta, o plano de cada agente cobrado.
      resource :cobranca_do_mes, only: [:show], controller: 'cobranca_do_mes'
      scope 'accounts/:account_id/agentes_cobrados/:agente', controller: 'agentes_cobrados' do
        post :comecar, as: :comecar_agente_cobrado
        post :liberar, as: :liberar_agente_cobrado
        post :tirar_liberacao, as: :tirar_liberacao_agente_cobrado
        post :parar, as: :parar_agente_cobrado
      end
      # Medir para cobrar e para mostrar retorno (entrega 7): cotações e SEGURADORAS ACIONADAS por
      # corretora e por período. Leitura — nada aqui limita volume.
      resource :insurance_measurement, only: [:show]
      # E9 (#2902): o uso da carteira de seguros por conta e por mês, só contagens. Leitura.
      resource :carteira_medida, only: [:show]
      resource :user_diagnostics, only: [:show, :create] do
        post :destroy_subscriptions, on: :collection
      end

      # order of resources affect the order of sidebar navigation in super admin
      resources :accounts, only: [:index, :new, :create, :show, :edit, :update, :destroy] do
        post :seed, on: :member
        post :reset_cache, on: :member
        post :toggle_prospecting, on: :member
        post :toggle_prospecting_research, on: :member
        post :toggle_prospecting_score_engine, on: :member
        post :toggle_insurance, on: :member
        post :bloquear_insurance, on: :member
        post :desbloquear_insurance, on: :member
        post :toggle_insurance_ramo, on: :member
        # #2899 e #2901 — as chaves da carteira de seguros: leitura de PDF e cotação da renovação.
        post :toggle_carteira, on: :member
        # #3331 — receber mensagens de grupos do WhatsApp nas caixas WAHA da conta.
        post :toggle_whatsapp_groups, on: :member
      end
      resources :prospecting_scoring_profiles, except: [:show]
      resources :users, only: [:index, :new, :create, :show, :edit, :update, :destroy] do
        delete :avatar, on: :member, action: :destroy_avatar
        post :resend_confirmation, on: :member
        post :impersonate, on: :member
        post :impersonation_link, on: :member
        post :check_email_suppression, on: :member
        post :clear_email_suppression, on: :member
        post :send_test_email, on: :member
      end

      resources :access_tokens, only: [:index, :show]
      resources :installation_configs, only: [:index, :new, :create, :show, :edit, :update]
      resources :agent_bots, only: [:index, :new, :create, :show, :edit, :update, :destroy] do
        delete :avatar, on: :member, action: :destroy_avatar
      end
      resources :platform_apps, only: [:index, :new, :create, :show, :edit, :update, :destroy]
      resources :platform_banners
      resource :instance_status, only: [:show]

      resources :search, only: [] do
        collection do
          get :accounts
          get :users
        end
      end

      resource :settings, only: [:show] do
        get :refresh, on: :collection
      end

      # resources that doesn't appear in primary navigation in super admin
      resources :account_users, only: [:new, :create, :show, :destroy]
    end
    authenticated :super_admin do
      mount Sidekiq::Web => '/monitoring/sidekiq'
    end
  end

  namespace :installation do
    get 'onboarding', to: 'onboarding#index'
    post 'onboarding', to: 'onboarding#create'
  end

  # ---------------------------------------------------------------------
  # Routes for swagger docs
  get '/swagger/*path', to: 'swagger#respond'
  get '/swagger', to: 'swagger#respond'

  # ----------------------------------------------------------------------
  # Routes for testing
  resources :widget_tests, only: [:index] unless Rails.env.production?
end
