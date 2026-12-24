require 'rails_helper'

# #4010: como cada pessoa quer ser avisada da venda no Direct.
RSpec.describe 'Avisos da venda', type: :request do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/avisos_da_venda" }

  before { account.enable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG) }

  def mudar(params) = put(url, params: params, headers: user.create_new_auth_token, as: :json)
  def meus = Crm::MetaAdsSaleAlert.find_by(account: account, user: user)

  it 'quem nunca mexeu recebe os três, e nada é gravado ao ler', :aggregate_failures do
    get url, headers: user.create_new_auth_token, as: :json

    expect(response.parsed_body)
      .to eq('wants' => true, 'price' => true, 'direct_stopped' => true, 'phone' => nil, 'no_phone' => false, 'whatsapp' => false,
             'device' => false)
    expect(meus).to be_nil
  end

  it 'diz quando um navegador da pessoa já recebe aviso' do
    allow(VapidService).to receive(:public_key).and_return('chave')
    user.notification_subscriptions.create!(
      subscription_type: 'browser_push', identifier: 'este-navegador',
      subscription_attributes: { endpoint: 'https://fcm.googleapis.com/fcm/send/1', p256dh: 'p', auth: 'a' }
    )

    get url, headers: user.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('device' => true)
  end

  it 'com a chave da conta desligada, ou sem login, não existe', :aggregate_failures do
    get url, as: :json
    expect(response).to have_http_status(:unauthorized)

    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    mudar(phone: '+5511987654321')
    expect(response).to have_http_status(:not_found)
  end

  it 'grava só o que veio, só da própria pessoa, e o número novo pede o modelo do oficial', :aggregate_failures do
    outra = Crm::MetaAdsSaleAlert.create!(account: account, user: create(:user, account: account), phone: '+5521977776666')

    expect { mudar(price: false, phone: '+55 11 98765-4321') }
      .to have_enqueued_job(Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob).with(account.id)
    expect(meus).to have_attributes(wants: true, price: false, direct_stopped: true, phone: '+5511987654321')
    expect(outra.reload.phone).to eq('+5521977776666')

    expect { mudar(price: true) }.not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob)
    expect(meus).to have_attributes(price: true, phone: '+5511987654321')
  end

  it '"não tenho outro número" tira o número, e um número novo desfaz isso', :aggregate_failures do
    mudar(phone: '+5511987654321')
    mudar(no_phone: true)
    expect(response.parsed_body).to include('phone' => nil, 'no_phone' => true)

    mudar(no_phone: false)
    expect(response.parsed_body).to include('phone' => nil, 'no_phone' => false)

    mudar(phone: '+5511987654321')
    expect(response.parsed_body).to include('phone' => '+5511987654321', 'no_phone' => false)
  end

  it 'recusa o número que não vale, o da própria empresa e a chave sem valor', :aggregate_failures do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511988887777', sync_templates: false,
                              validate_provider_config: false)

    { { phone: '123' } => 'invalid_phone', { phone: '+5511988887777' } => 'company_number', { wants: nil } => 'invalid' }.each do |params, erro|
      mudar(params)
      expect([params, response.status, response.parsed_body['error']]).to eq([params, 422, erro])
    end
    expect(meus).to be_nil
  end

  it 'valor de outro tipo não apaga o número', :aggregate_failures do
    mudar(phone: '+5511987654321')

    [{ no_phone: 'não' }, { phone: false }, { phone: { a: 1 } }, { price: 'talvez' }].each do |params|
      mudar(params)
      expect([params, response.status, response.parsed_body['error']]).to eq([params, 422, 'invalid'])
    end
    expect(meus).to have_attributes(phone: '+5511987654321', no_phone_at: nil, price: true)
  end
end
