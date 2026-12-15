require 'rails_helper'

RSpec.describe 'Super Admin accounts API', type: :request do
  include ActiveJob::TestHelper

  let!(:super_admin) { create(:super_admin) }
  let!(:account) { create(:account) }

  describe 'GET /super_admin/accounts' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get '/super_admin/accounts'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/accounts'
        expect(response).to have_http_status(:success)
        expect(response.body).to include('New account')
        expect(response.body).to include(account.name)
      end
    end
  end

  describe 'GET /super_admin/accounts/{account_id}' do
    context 'when it is an authenticated user' do
      it 'shows effective Captain model routing', if: ChatwootApp.enterprise? do
        account.update!(captain_models: { 'editor' => 'gpt-5.1', 'conversation_completion' => 'gpt-5.2' })
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}"
        document = Nokogiri::HTML(response.body)
        summaries = document.css('details summary').map { |summary| summary.text.squish }
        routing_panel = document.at_css('#captain_models').parent.at_css('details')
        completion_card = routing_panel.css('.rounded-md').find { |card| card.text.include?('conversation_completion') }

        expect(response).to have_http_status(:success)
        expect(document.at_css('#captain_models').text.squish).to eq('Captain models')
        expect(summaries).to include('View model routing')
        expect(summaries).not_to include('All features', 'Captain models')
        expect(routing_panel.text.squish).to include('Customer features', 'Internal features')
        expect(completion_card.text.squish).to include('Inactive conversation completion evaluator', 'GPT-5.2', 'Account override')
        expect(response.body).to include('Editor', 'OpenAI', 'openai', 'gpt-5.1', 'Help center query translation', 'Default')
      end

      it 'shows the installation model for internal routing on self-hosted Enterprise', if: ChatwootApp.enterprise? do
        allow(ChatwootApp).to receive(:self_hosted_paid?).and_return(true)
        InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_MODEL').update!(value: 'gpt-5.1')
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}"
        document = Nokogiri::HTML(response.body)
        routing_panel = document.at_css('#captain_models').parent.at_css('details')
        completion_card = routing_panel.css('.rounded-md').find { |card| card.text.include?('conversation_completion') }

        expect(response).to have_http_status(:success)
        expect(completion_card.text.squish).to include(
          'Inactive conversation completion evaluator',
          'GPT-5.1',
          'Installation setting'
        )
      end
    end
  end

  describe 'GET /super_admin/accounts/{account_id}/edit' do
    context 'when it is an authenticated user' do
      it 'renders separate Captain model selectors for customer and internal AI features', if: ChatwootApp.enterprise? do
        allow(ChatwootApp).to receive(:self_hosted_paid?).and_return(true)
        InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_MODEL').update!(value: 'gpt-5.1')
        account.update!(captain_models: { 'editor' => 'gpt-5.1' })
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"

        expect(response).to have_http_status(:success)
        Llm::Models.feature_keys.each do |feature_key|
          expect(response.body).to include("account[captain_models][#{feature_key}]")
        end
        Llm::Models.internal_feature_keys.each do |feature_key|
          expect(response.body).to include("account[captain_models][#{feature_key}]")
        end

        document = Nokogiri::HTML(response.body)
        editor_select = document.at_css('select[name="account[captain_models][editor]"]')
        completion_select = document.at_css('select[name="account[captain_models][conversation_completion]"]')
        default_model_id = Llm::Models.default_model_for('editor')
        default_model = Llm::Models.model_config(default_model_id)['display_name']

        expect(response.body).to include('Customer features', 'Internal features')
        expect(editor_select.at_css('option[value=""]').text.squish).to eq("Use default: #{default_model} (#{default_model_id})")
        expect(completion_select.at_css('option[value=""]').text.squish).to eq('Use installation model: GPT-5.1 (gpt-5.1)')
        expect(completion_select.css('option').pluck('value')).to eq([''] + Llm::Models.models_for('conversation_completion'))
      end

      it 'leaves Calls on mobile out of the feature list', if: ChatwootApp.enterprise? do
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"

        expect(response.body).to include('enabled_features[feature_channel_voice]')
        expect(response.body).not_to include('enabled_features[feature_mobile_voice_push]')
      end

      it 'shows the Captain V2 assistant default in the model selector', if: ChatwootApp.enterprise? do
        account.enable_features!('captain_integration')
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"

        document = Nokogiri::HTML(response.body)
        assistant_select = document.at_css('select[name="account[captain_models][assistant]"]')
        default_model_id = Llm::FeatureRouter::CAPTAIN_V2_ASSISTANT_MODEL
        default_model = Llm::Models.model_config(default_model_id)['display_name']

        expect(response).to have_http_status(:success)
        expect(assistant_select.at_css('option[value=""]').text.squish).to eq("Use default: #{default_model} (#{default_model_id})")
      end
    end
  end

  describe 'PATCH /super_admin/accounts/{account_id}' do
    context 'when it is an authenticated user' do
      it 'updates Captain model overrides without changing unrelated settings' do
        account.update!(
          captain_models: { 'editor' => 'gpt-5.1' },
          keep_pending_on_bot_failure: true
        )
        sign_in(super_admin, scope: :super_admin)

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    editor: '',
                    assistant: 'gpt-5.2',
                    conversation_completion: 'gpt-5.2'
                  }
                }
              }

        expect(response).to have_http_status(:redirect)
        expect(account.reload.captain_models).to eq(
          'assistant' => 'gpt-5.2',
          'conversation_completion' => 'gpt-5.2'
        )
        expect(account.keep_pending_on_bot_failure).to be true
      end

      context 'with a hidden feature' do
        before { sign_in(super_admin, scope: :super_admin) }

        def update_with_voice_channel
          patch "/super_admin/accounts/#{account.id}",
                params: {
                  account: { name: account.name, locale: account.locale, status: account.status },
                  enabled_features: { feature_channel_voice: true }
                }
        end

        it 'keeps Calls on mobile on when the form is saved' do
          account.enable_features!('mobile_voice_push')

          update_with_voice_channel

          expect(account.reload.feature_enabled?('channel_voice')).to be true
          expect(account.feature_enabled?('mobile_voice_push')).to be true
        end

        it 'keeps Calls on mobile off when the form is saved' do
          account.disable_features!('mobile_voice_push')

          update_with_voice_channel

          expect(account.reload.feature_enabled?('mobile_voice_push')).to be false
        end
      end

      it 'rejects invalid Captain model overrides' do
        sign_in(super_admin, scope: :super_admin)
        existing_captain_models = account.captain_models

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    help_center_query_translation: 'gpt-5.1'
                  }
                }
              }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include('not a valid model for help_center_query_translation')
        expect(account.reload.captain_models).to eq(existing_captain_models)
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/reset_cache' do
    before do
      create(:label, account: account)
      create(:inbox, account: account)
      create(:team, account: account)
    end

    after do
      Conversations::UnreadCounts::Store.clear_account!(account.id)
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        expect(account.cache_keys.keys).to contain_exactly(:inbox, :label, :team, :canned_response)
        sign_in(super_admin, scope: :super_admin)

        now_timestamp = Time.now.utc.to_i
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Cache keys cleared')

        range = now_timestamp..(now_timestamp + 10)
        expect(account.reload.cache_keys.values.all? { |v| range.cover?(v.to_i) }).to be(true)
      end

      it 'clears conversation unread count cache' do
        inbox = account.inboxes.first
        store = Conversations::UnreadCounts::Store
        inbox_key = store.inbox_key(account.id, inbox.id)
        store.mark_base_ready!(account.id)
        store.add_base_membership(account_id: account.id, inbox_id: inbox.id, label_ids: [], conversation_id: 1)

        sign_in(super_admin, scope: :super_admin)
        post "/super_admin/accounts/#{account.id}/reset_cache"

        expect(response).to have_http_status(:redirect)
        expect(store.base_ready?(account.id)).to be(false)
        expect(store.counts_for_keys([inbox_key])).to eq(inbox_key => 0)
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/toggle_insurance' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/super_admin/accounts/#{account.id}/toggle_insurance", params: { enabled: true }
        expect(response).to have_http_status(:redirect)
        expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be false
      end
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'enables insurance for the account' do
        post "/super_admin/accounts/#{account.id}/toggle_insurance", params: { enabled: true }

        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Autonomia Insurance enabled')
        expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be true
      end

      it 'disables insurance for the account' do
        Autonomia::Insurance::Config.enable_for!(account)

        post "/super_admin/accounts/#{account.id}/toggle_insurance", params: { enabled: false }

        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Autonomia Insurance disabled')
        expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be false
      end

      # #3719 PR 3a: a marca é a liberação sem cobrança, espelhada no plano.
      it 'liga a liberação no plano da Cotação junto com a marca' do
        post "/super_admin/accounts/#{account.id}/toggle_insurance", params: { enabled: true }

        expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao')).to have_attributes(liberado: true, origem: 'super_admin')
      end
    end
  end

  # #3719 PR 3a: o freio da Cotação na conta.
  describe 'POST /super_admin/accounts/{account_id}/bloquear_insurance e desbloquear_insurance' do
    it 'sem login não bloqueia' do
      post "/super_admin/accounts/#{account.id}/bloquear_insurance"

      expect(response).to have_http_status(:redirect)
      expect(Autonomia::Insurance::Config.bloqueada?(account.reload)).to be(false)
    end

    it 'bloqueia com a hora e desbloqueia devolvendo a conta como estava' do
      sign_in(super_admin, scope: :super_admin)
      Autonomia::Insurance::Config.enable_for!(account)

      post "/super_admin/accounts/#{account.id}/bloquear_insurance"
      expect(flash[:notice]).to eq(I18n.t('super_admin.cotacao_bloqueio.bloqueada'))
      expect(Autonomia::Insurance::Config.bloqueada_em(account.reload)).to be_within(1.minute).of(Time.current)
      expect(Autonomia::Insurance::Config.account_enabled?(account)).to be(true)

      post "/super_admin/accounts/#{account.id}/desbloquear_insurance"
      expect(flash[:notice]).to eq(I18n.t('super_admin.cotacao_bloqueio.desbloqueada'))
      expect(Autonomia::Insurance::Config.bloqueada?(account.reload)).to be(false)
      expect(Autonomia::Insurance::Config.account_enabled?(account)).to be(true)
    end
  end

  # O RAMO ALÉM DE AUTO, LIGADO CONTA A CONTA (chat#323): residencial primeiro na conta de teste.
  describe 'POST /super_admin/accounts/{account_id}/toggle_insurance_ramo' do
    def liberado?
      Autonomia::Insurance::Config.ramo_liberado?(account.reload, 'residencial')
    end

    it 'sem login não libera' do
      post "/super_admin/accounts/#{account.id}/toggle_insurance_ramo", params: { ramo: 'residencial', enabled: true }

      expect(liberado?).to be false
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'libera e bloqueia residencial na conta' do
        post "/super_admin/accounts/#{account.id}/toggle_insurance_ramo", params: { ramo: 'residencial', enabled: true }
        expect(flash[:notice]).to eq('Autonomia Insurance residencial enabled')
        expect(liberado?).to be true

        post "/super_admin/accounts/#{account.id}/toggle_insurance_ramo", params: { ramo: 'residencial', enabled: false }
        expect(liberado?).to be false
      end

      it 'recusa ramo que nenhum especialista mantido tem, e auto' do
        %w[bike auto].each do |ramo|
          post "/super_admin/accounts/#{account.id}/toggle_insurance_ramo", params: { ramo: ramo, enabled: true }

          expect(flash[:alert]).to eq('Ramo desconhecido')
          expect(Autonomia::Insurance::Config.ramo_liberado?(account.reload, ramo)).to be false
        end
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/toggle_prospecting' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/super_admin/accounts/#{account.id}/toggle_prospecting", params: { enabled: true }
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'enables prospecting for the account' do
        post "/super_admin/accounts/#{account.id}/toggle_prospecting", params: { enabled: true }

        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Autonomia Prospecting enabled')
        expect(Autonomia::Prospecting::Config.enabled?(account.reload)).to be true
        # #3912: a marca é a liberação sem cobrança; sozinha, ela basta (nenhum plano nasce).
        expect(Autonomia::Agents::Contratados::Gratis.estado(account, 'prospeccao').situacao).to eq('liberado')
        expect(Autonomia::PlanoDeAgente.de(account, 'prospeccao')).to be_nil
      end

      it 'disables prospecting for the account' do
        Autonomia::Prospecting::Config.enable_for!(account)

        post "/super_admin/accounts/#{account.id}/toggle_prospecting", params: { enabled: false }

        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Autonomia Prospecting disabled')
        expect(Autonomia::Prospecting::Config.enabled?(account.reload)).to be false
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/toggle_prospecting_research' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized and keeps research off' do
        post "/super_admin/accounts/#{account.id}/toggle_prospecting_research", params: { enabled: true }

        expect(response).to have_http_status(:redirect)
        expect(Autonomia::Prospecting::Config.research_enabled?(account.reload)).to be false
      end
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'enables and disables research without touching the prospecting module' do
        Autonomia::Prospecting::Config.enable_for!(account)

        post "/super_admin/accounts/#{account.id}/toggle_prospecting_research", params: { enabled: true }
        expect(flash[:notice]).to eq('Prospecting research enabled')
        expect(Autonomia::Prospecting::Config.research_enabled?(account.reload)).to be true

        post "/super_admin/accounts/#{account.id}/toggle_prospecting_research", params: { enabled: false }
        expect(flash[:notice]).to eq('Prospecting research disabled')
        expect(Autonomia::Prospecting::Config.research_enabled?(account.reload)).to be false
        expect(Autonomia::Prospecting::Config.enabled?(account)).to be true
      end

      it 'shows the research switch next to the prospecting switch on the account page' do
        get "/super_admin/accounts/#{account.id}"

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Enable Autonomia Prospecting', 'Enable Prospecting research')
        # O aceite da E0 pede os três interruptores no console: módulo, pesquisa e funções personalizadas (#683).
        expect(response.body).to include('Custom Roles')
        expect(response.body).to include("/super_admin/accounts/#{account.id}/toggle_prospecting_research")
      end
    end
  end

  describe 'DELETE /super_admin/accounts/{account_id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/super_admin/accounts/#{account.id}"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'Deletes the account' do
        total_accounts = Account.count
        sign_in(super_admin, scope: :super_admin)

        perform_enqueued_jobs(only: DeleteObjectJob) do
          delete "/super_admin/accounts/#{account.id}"
        end

        expect(Account.count).to eq(total_accounts - 1)
      end
    end
  end

  # As chaves da carteira de seguros por conta (E6 #2899 e E8 #2901): a leitura de PDF e a cotação da renovação.
  describe 'POST /super_admin/accounts/{account_id}/toggle_carteira' do
    it 'sem login não liga nada' do
      post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'cotacao', enabled: true }

      expect(response).to have_http_status(:redirect)
      expect(Carteira::Cotacao::Liberada.para?(account.reload)).to be false
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'liga e desliga a cotação da renovação, sem mexer na leitura de PDF' do
        post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'cotacao', enabled: true }
        expect(flash[:notice]).to eq('Insurance renewal quote enabled')
        expect([Carteira::Cotacao::Liberada.para?(account.reload), Carteira::Leitor::Liberado.para?(account)]).to eq([true, false])

        post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'cotacao', enabled: false }
        expect(flash[:notice]).to eq('Insurance renewal quote disabled')
        expect(Carteira::Cotacao::Liberada.para?(account.reload)).to be false
      end

      it 'liga e desliga a leitura de PDF' do
        post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'leitura', enabled: true }
        expect(flash[:notice]).to eq('Insurance policy PDF reading enabled')
        expect([Carteira::Leitor::Liberado.para?(account.reload), Carteira::Cotacao::Liberada.para?(account)]).to eq([true, false])

        post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'leitura', enabled: false }
        expect(Carteira::Leitor::Liberado.para?(account.reload)).to be false
      end

      it 'recusa chave desconhecida sem repetir o valor' do
        post "/super_admin/accounts/#{account.id}/toggle_carteira", params: { chave: 'outra<b>', enabled: true }

        expect(flash[:alert]).to eq('Unknown insurance key')
        expect(account.reload.internal_attributes.to_h.keys).not_to include('outra<b>')
      end

      it 'mostra os dois botões na página da conta' do
        get "/super_admin/accounts/#{account.id}"

        expect(response.body).to include('Enable Insurance policy PDF reading', 'Enable Insurance renewal quote')
      end
    end
  end

  # #3331 — receber mensagens de grupos do WhatsApp nas caixas WAHA da conta.
  describe 'POST /super_admin/accounts/{account_id}/toggle_whatsapp_groups' do
    it 'sem login não liga nada' do
      post "/super_admin/accounts/#{account.id}/toggle_whatsapp_groups", params: { enabled: true }

      expect(response).to have_http_status(:redirect)
      expect(Waha::GruposDaConta.ligada?(account.reload)).to be false
    end

    context 'when it is an authenticated user' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'liga e desliga, e o aviso diz que as caixas que já existem não mudaram' do
        expect(Waha::Client).not_to receive(:new)

        post "/super_admin/accounts/#{account.id}/toggle_whatsapp_groups", params: { enabled: true }
        expect(flash[:notice]).to eq(I18n.t('waha_grupos_da_conta.ligou'))
        expect(Waha::GruposDaConta.ligada?(account.reload)).to be true

        post "/super_admin/accounts/#{account.id}/toggle_whatsapp_groups", params: { enabled: false }
        expect(flash[:notice]).to eq(I18n.t('waha_grupos_da_conta.desligou'))
        expect(Waha::GruposDaConta.ligada?(account.reload)).to be false
      end

      it 'mostra na página da conta o estado, o botão e o aviso sobre as caixas que já existem' do
        get "/super_admin/accounts/#{account.id}"
        expect(response.body).to include(I18n.t('waha_grupos_da_conta.titulo'), I18n.t('waha_grupos_da_conta.caixas_que_ja_existem'),
                                         I18n.t('waha_grupos_da_conta.esta_desligado'), I18n.t('waha_grupos_da_conta.ligar'))

        Waha::GruposDaConta.ligar!(account)
        get "/super_admin/accounts/#{account.id}"
        expect(response.body).to include(I18n.t('waha_grupos_da_conta.esta_ligado'), I18n.t('waha_grupos_da_conta.desligar'))
      end
    end
  end
end
