require 'rails_helper'

# #3325: a resposta da caixa do WhatsApp API traz os dados do conector apenas para quem administra canais (administrador
# ou função com integration_manage). Salvar sem esses dados mantém os gravados. Fica em spec/enterprise: a metade de
# função personalizada do permission_granted? é EE.
RSpec.describe 'Dados do conector na resposta da caixa', :aggregate_failures, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:endereco) { 'https://conector.example.com/webhooks/caixa/app_teste' }
  let(:ligacao) do
    { 'provider' => 'waha', 'session' => 'sessao-teste', 'app_id' => 'app_teste', 'phone_numbers_app_id' => 'br_teste',
      'account_token_owner_user_id' => admin.id, 'provisioning_pending' => true }
  end
  let(:dados_do_conector) { ligacao.except('provider') }
  let(:ajustes) { { 'kind' => 'human', 'campaign_channel_type' => 'whatsapp_api', 'whatsapp_api_provider' => 'waha' } }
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
        expect(canal.reload.additional_attributes).to eq(ligacao.merge(janela))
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

    it 'trocar a ligação com o conector pede integration_manage, como trocar o endereço' do
      gestor = com_funcao('inbox_manage')

      ligacao.each_key do |chave|
        salvar(gestor, caixa, channel: { additional_attributes: { chave => 'outro' } })
        expect(response).to have_http_status(:unauthorized)
      end
      expect(canal.reload.additional_attributes).to eq(atributos)

      salvar(com_funcao('inbox_manage', 'integration_manage'), caixa, channel: { additional_attributes: { 'app_id' => 'app_novo' } })
      expect(response).to have_http_status(:ok)
      expect(canal.reload.additional_attributes).to eq(ligacao.merge('app_id' => 'app_novo'))
    end

    it 'a caixa API que não é do WhatsApp API continua trocando os atributos inteiros' do
      outra = create(:channel_api, account: account, additional_attributes: { 'session' => 'do cliente', 'app_id' => '9' })

      salvar(com_funcao('inbox_manage'), outra.inbox, channel: { additional_attributes: { 'session' => 'nova' } })

      expect(response).to have_http_status(:ok)
      expect(outra.reload.additional_attributes).to eq('session' => 'nova')
    end
  end
end
