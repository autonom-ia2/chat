require 'rails_helper'

# #3860: a conexão assistida do Instagram saiu do Super Admin. A página da conta não mostra a chave, e salvar a conta
# continua funcionando nas duas edições.
RSpec.describe 'Super Admin account without the retired Instagram assisted onboarding', type: :request do
  let(:account) { create(:account) }
  let(:path) { "/super_admin/accounts/#{account.id}" }

  before do
    sign_in(create(:super_admin), scope: :super_admin)
    account.enable_features!('channel_instagram', 'instagram_assisted_onboarding', 'labels')
  end

  def mostra_a_chave?(body)
    document = Nokogiri::HTML(body)
    document.css('input').any? { |input| input['name'].to_s.include?('instagram_assisted_onboarding') } ||
      ['assisted onboarding', 'conexão assistida'].any? { |nome| document.text.downcase.include?(nome) }
  end

  it 'does not show the key on the account page' do
    get path

    expect(response).to have_http_status(:ok)
    expect(mostra_a_chave?(response.body)).to be(false)
  end

  it 'does not show the key on the account edit page' do
    get "#{path}/edit"

    expect(response).to have_http_status(:ok)
    expect(mostra_a_chave?(response.body)).to be(false)
  end

  it 'saves the account and keeps the other features' do
    params = { account: { name: 'Conta renomeada' } }
    if ChatwootApp.enterprise?
      # O formulário do Enterprise manda a lista que ele mostra, e a chave aposentada não está nela.
      mostradas = account.all_features.except(*SuperAdmin::AccountFeaturesHelper.account_features.select { |f| f['deprecated'] }.pluck('name'))
      params[:enabled_features] = mostradas.to_h { |name, enabled| ["feature_#{name}", enabled.to_s] }
    end

    patch path, params: params

    expect(response).to have_http_status(:redirect)
    account.reload
    expect(account.name).to eq('Conta renomeada')
    expect(account.feature_enabled?('labels')).to be(true)
    expect(account.feature_enabled?('channel_instagram')).to be(true)
  end
end
