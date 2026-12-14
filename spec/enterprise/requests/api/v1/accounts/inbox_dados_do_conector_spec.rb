require 'rails_helper'

# #3325: a resposta da caixa do WhatsApp API traz os dados do conector apenas para quem administra canais (administrador
# ou função com integration_manage). A ligação da caixa com o conector é gravada só pelo servidor: salvar sem esses dados
# mantém os gravados. Fica em spec/enterprise: a metade de função personalizada do permission_granted? é EE.
RSpec.describe 'Dados do conector na resposta da caixa', :aggregate_failures, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:endereco) { 'https://conector.example.com/webhooks/caixa/app_teste' }
  let(:ligacao) do
    { 'provider' => 'waha', 'session' => 'sessao-teste', 'app_id' => 'app_teste', 'phone_numbers_app_id' => 'br_teste',
      'account_token_owner_user_id' => admin.id, 'provisioning_pending' => true }
  end
  let(:dados_do_conector) { ligacao.except('provider') }
  let(:campanha) { { 'campaign_channel_type' => 'whatsapp_api', 'whatsapp_api_provider' => 'waha' } }
  let(:ajustes) { campanha.merge('kind' => 'human') }
  let(:atributos) { ligacao.merge(ajustes) }
  let(:canal) { create(:channel_api, account: account, webhook_url: endereco, additional_attributes: atributos) }
  let(:caixa) { canal.inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/inboxes" }

  def com_funcao(*permissions)
    user = create(:user, account: account, role: :agent)
    user.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissions))
    user
  end

  def agente_da_caixa(inbox)
    create(:user, account: account, role: :agent).tap { |user| create(:inbox_member, inbox: inbox, user: user) }
  end

  # A mesma caixa, como a lista e a tela dela a recebem.
  def na_lista_e_na_caixa(user, inbox)
    headers = user.create_new_auth_token
    get base, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    na_lista = response.parsed_body['payload'].find { |item| item['id'] == inbox.id }

    get "#{base}/#{inbox.id}", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    [na_lista, response.parsed_body]
  end

  def salvar(user, inbox, params)
    patch "#{base}/#{inbox.id}", params: params, headers: user.create_new_auth_token, as: :json
  end

  describe 'leitura' do
    it 'o administrador recebe tudo, inclusive o secret que o conector lê' do
      na_lista_e_na_caixa(admin, caixa).each do |resposta|
        expect(resposta['webhook_url']).to eq(endereco)
        expect(resposta['additional_attributes']).to eq(atributos)
        expect(resposta['secret']).to eq(canal.secret).and(be_present)
      end
    end

    it 'o token de API do administrador recebe tudo, como o conector o usa' do
      get "#{base}/#{caixa.id}", headers: { api_access_token: admin.access_token.token }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['secret']).to eq(canal.secret).and(be_present)
      expect(response.parsed_body['webhook_url']).to eq(endereco)
      expect(response.parsed_body['additional_attributes']).to eq(atributos)
    end

    it 'a função com integration_manage recebe os dados do conector, sem o secret' do
      na_lista_e_na_caixa(com_funcao('inbox_view', 'integration_manage'), caixa).each do |resposta|
        expect(resposta['webhook_url']).to eq(endereco)
        expect(resposta['additional_attributes']).to eq(atributos)
        expect(resposta).not_to have_key('secret')
      end
    end

    it 'o agente e a função sem integration_manage recebem a caixa sem os dados do conector' do
      [agente_da_caixa(caixa), com_funcao('inbox_view'), com_funcao('inbox_manage')].each do |user|
        na_lista_e_na_caixa(user, caixa).each do |resposta|
          expect(resposta).not_to have_key('webhook_url')
          expect(resposta).not_to have_key('secret')
          expect(resposta['additional_attributes']).to eq(ajustes.merge('provider' => 'waha'))
          expect(resposta['waha_provider']).to be(true)
          expect(resposta['inbox_identifier']).to eq(canal.identifier)
        end
      end
    end

    it 'a caixa API que não é do WhatsApp API continua igual para o agente' do
      outra = create(:channel_api, account: account, webhook_url: 'https://example.com/integracao',
                                   additional_attributes: { 'session' => 'do cliente', 'app_id' => '9' })

      na_lista_e_na_caixa(agente_da_caixa(outra.inbox), outra.inbox).each do |resposta|
        expect(resposta['webhook_url']).to eq('https://example.com/integracao')
        expect(resposta['additional_attributes']).to eq('session' => 'do cliente', 'app_id' => '9')
      end
    end
  end

  describe 'salvar' do
    it 'sem os dados do conector, mantém os gravados e grava o ajuste enviado' do
      [com_funcao('inbox_manage'), admin].each_with_index do |user, indice|
        janela = { 'agent_reply_time_window' => indice + 1 }
        salvar(user, caixa, name: "Nome #{indice}", channel: { additional_attributes: janela })

        expect(response).to have_http_status(:ok)
        expect(caixa.reload.name).to eq("Nome #{indice}")
        expect(canal.reload.additional_attributes).to eq(ligacao.merge(campanha).merge(janela))
        expect(canal.webhook_url).to eq(endereco)
      end
    end

    it 'mandar de volta o que recebeu não muda nada no canal nem devolve os dados do conector' do
      gestor = com_funcao('inbox_manage')
      recebido = na_lista_e_na_caixa(gestor, caixa).last['additional_attributes']

      salvar(gestor, caixa, name: 'Novo nome', channel: { additional_attributes: recebido })

      expect(response).to have_http_status(:ok)
      expect(canal.reload.additional_attributes).to eq(atributos)
      expect(response.parsed_body).not_to have_key('webhook_url')
      expect(response.parsed_body['additional_attributes']).to eq(recebido)
    end

    it 'sem a marca do convite, ela continua gravada' do
      convite = { 'autonomia_invite_connection' => { 'user_id' => 1, 'status' => 'connected' } }
      canal.update!(additional_attributes: atributos.merge(convite))

      salvar(admin, caixa, channel: { additional_attributes: { 'agent_reply_time_window' => 5 } })

      expect(response).to have_http_status(:ok)
      expect(canal.reload.additional_attributes).to include(convite)
    end

    it 'a caixa API que não é do WhatsApp API continua trocando os atributos dela' do
      outra = create(:channel_api, account: account, additional_attributes: campanha.merge('provider' => 'crm', 'origem' => 'site'))

      salvar(com_funcao('inbox_manage'), outra.inbox, channel: { additional_attributes: { 'origem' => 'app' } })

      expect(response).to have_http_status(:ok)
      expect(outra.reload.additional_attributes).to eq(campanha.merge('origem' => 'app'))
    end
  end

  describe 'a ligação com o conector é gravada só pelo servidor' do
    let(:mensagem) { I18n.t('errors.inboxes.connector_link') }
    let(:quem_gerencia) { [admin, com_funcao('inbox_manage'), com_funcao('inbox_manage', 'integration_manage')] }

    def criar(user, enviados)
      post base, params: { name: 'Nova', channel: { type: 'api', webhook_url: '', additional_attributes: enviados } },
                 headers: user.create_new_auth_token, as: :json
    end

    def espera_recusa
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(mensagem)
    end

    it 'não é criada pela API de caixas' do
      quem_gerencia.each do |user|
        ligacao.each do |chave, valor|
          expect { criar(user, { chave => valor }) }.not_to change(Channel::Api, :count)
          espera_recusa
        end
      end
    end

    it 'não é posta numa caixa API que já existe' do
      outra = create(:channel_api, account: account, additional_attributes: { 'origem' => 'site' })

      quem_gerencia.each do |user|
        ligacao.each do |chave, valor|
          salvar(user, outra.inbox, name: 'Outro nome', channel: { additional_attributes: { 'origem' => 'site', chave => valor } })
          espera_recusa
        end
      end
      expect(outra.reload.additional_attributes).to eq('origem' => 'site')
      expect(outra.inbox.reload.name).not_to eq('Outro nome')
    end

    it 'não é trocada nem apagada na caixa que já é do WhatsApp API' do
      envios = ligacao.keys.product(['outro', '', nil])

      quem_gerencia.each do |user|
        envios.each do |chave, valor|
          salvar(user, caixa, channel: { additional_attributes: { chave => valor } })
          espera_recusa
        end
      end
      expect(canal.reload.additional_attributes).to eq(atributos)
    end

    it 'a trava de trazer conversas não é ligada nem desligada pela API de caixas' do
      valores = [true, 'true', false]
      quem_gerencia.each do |user|
        valores.each do |valor|
          salvar(user, caixa, channel: { additional_attributes: { Waha::Trazidas::LIBERADA => valor } })
          espera_recusa
        end
      end
      expect(canal.reload.additional_attributes).to eq(atributos)

      liberada = atributos.merge(Waha::Trazidas::LIBERADA => true)
      canal.update!(additional_attributes: liberada)
      salvar(admin, caixa, channel: { additional_attributes: { Waha::Trazidas::LIBERADA => false } })
      espera_recusa
      salvar(admin, caixa, name: 'Novo nome', channel: { additional_attributes: { 'agent_reply_time_window' => 3 } })
      expect(response).to have_http_status(:ok)
      expect(canal.reload.additional_attributes)
        .to eq(ligacao.merge(campanha).merge(Waha::Trazidas::LIBERADA => true, 'agent_reply_time_window' => 3))
    end

    it 'com os mesmos valores, salva e mantém como estava gravado' do
      iguais = atributos.merge('account_token_owner_user_id' => admin.id.to_s, 'agent_reply_time_window' => 3)

      salvar(admin, caixa, name: 'Novo nome', channel: { additional_attributes: iguais })

      expect(response).to have_http_status(:ok)
      expect(caixa.reload.name).to eq('Novo nome')
      expect(canal.reload.additional_attributes).to eq(atributos.merge('agent_reply_time_window' => 3))
    end

    it 'a caixa API comum continua sendo criada com os atributos dela' do
      criar(com_funcao('inbox_manage'), { 'provider' => 'crm', 'origem' => 'site' })

      expect(response).to have_http_status(:ok)
      expect(Channel::Api.last.additional_attributes).to eq('provider' => 'crm', 'origem' => 'site')
    end

    context 'when the server writes it' do
      let(:motor) { instance_double(Waha::Client, create_session: nil, delete_app: nil, delete_session: nil) }

      before do
        allow(Waha::Client).to receive(:new).and_return(motor)
        allow(motor).to receive(:get_session).and_raise(Waha::Client::NotFound.new('404', status: 404))
      end

      around do |example|
        with_modified_env(WAHA_API_URL: 'https://waha.example', WAHA_API_KEY: 'chave', CHATWOOT_BASE_URL: 'https://chat.example') { example.run }
      end

      it 'a tela de criar caixa do WhatsApp API continua criando a caixa ligada' do
        post "/api/v1/accounts/#{account.id}/waha_inboxes", params: { phone: '5511999999999', name: 'Reserva' },
                                                            headers: com_funcao('inbox_manage').create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(Inbox.find(response.parsed_body['id']).channel.additional_attributes)
          .to include('provider' => 'waha', 'session' => '5511999999999', 'app_id' => be_present)
      end

      it 'o convite continua criando a caixa ligada, com a marca dele' do
        pessoa = create(:user, account: account, role: :agent)
        convite = { 'create_whatsapp_api_inbox' => true, 'whatsapp_api_phone' => '5511999999999', 'invited_by_user_id' => admin.id }

        criada = Autonomia::Sso::InvitationInboxes.new(account, convite, pessoa).apply!

        expect(criada.channel.reload.additional_attributes)
          .to include('provider' => 'waha', 'session' => '5511999999999',
                      'autonomia_invite_connection' => include('user_id' => pessoa.id, 'status' => 'pending'))
      end
    end
  end
end
