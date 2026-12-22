require 'rails_helper'

# O link do Direct na tela do canal (#4012).
RSpec.describe 'Api::V1::Accounts::Inboxes::InstagramLink', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:arroba) { +'lojaexemplo' }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    cliente = instance_double(Instagram::CommentsClient)
    allow(Instagram::CommentsClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:username) { Meta::AdsGraphClient::Result.new(ok: true, http_code: 200, data: { 'username' => arroba.dup }) }
  end

  def pedir(verbo, acao = nil, user: admin, caixa: inbox, **params)
    endereco = ["/api/v1/accounts/#{account.id}/inboxes/#{caixa.id}/instagram_link", acao].compact.join('/')
    public_send(verbo, endereco, params: params, headers: user.create_new_auth_token, as: :json)
    response
  end

  it 'mostra o link e guarda a mensagem, com o histórico', :aggregate_failures do
    expect(pedir(:get).parsed_body).to include('endereco' => 'ig.me/m/lojaexemplo', 'antigo' => nil, 'chegadas' => 0, 'agente' => nil)

    expect(pedir(:put, mensagem: 'Bem-vindo!').parsed_body).to include('mensagem' => 'Bem-vindo!')
    expect(Audited.audit_class.where(action: 'instagram_direct_link').sole)
      .to have_attributes(user_id: admin.id, audited_changes: { 'inbox_id' => inbox.id, 'action' => 'message' })
    expect(pedir(:put, mensagem: ' ')).to have_http_status(:unprocessable_entity)
  end

  it 'copiar guarda o @ que foi junto; "Já troquei" tira o aviso', :aggregate_failures do
    expect(pedir(:post, 'copiado', arroba: 'lojaexemplo')).to have_http_status(:no_content)
    arroba.replace('lojanova')

    expect(pedir(:get).parsed_body).to include('antigo' => 'ig.me/m/lojaexemplo')
    expect(pedir(:post, 'trocado', arroba: 'lojanova').parsed_body).to include('endereco' => 'ig.me/m/lojanova', 'antigo' => nil)
  end

  it 'agente comum não muda, e não existe sem a flag nem em outro canal', :aggregate_failures do
    agente = create(:user, account: account, role: :agent)
    [[:put, nil], [:post, 'trocado']].each { |verbo, acao| expect(pedir(verbo, acao, user: agente)).to have_http_status(:unauthorized) }
    [create(:inbox, account: account), create(:channel_instagram).inbox].each do |caixa|
      expect(pedir(:get, caixa: caixa)).to have_http_status(:not_found)
    end

    account.disable_features!('instagram_portas_de_entrada')
    expect(pedir(:get)).to have_http_status(:not_found)
  end
end
