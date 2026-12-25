require 'rails_helper'

# #4087 (5.9): quem ainda não tem a chave começa com a nossa; colou a dela, a nossa deixa de ser usada.
RSpec.describe Crm::Ai::CredentialResolver do
  let(:account) { create(:account) }

  def chave_da_conta(settings)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: settings)
  end

  before do
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'sk-da-plataforma')
  end

  it 'troca a chave da plataforma pela da conta assim que ela entra' do
    expect(described_class.new(account: account).resolve).to include(api_key: 'sk-da-plataforma', source: :system)

    chave_da_conta('enabled' => true, 'api_key' => 'sk-da-conta')
    expect(described_class.new(account: account).resolve).to include(api_key: 'sk-da-conta', source: :hook)
  end

  it 'não volta para a da plataforma se a conta desligar a dela' do
    chave_da_conta('enabled' => false, 'api_key' => 'sk-da-conta')

    expect(described_class.new(account: account).resolve).to be_nil
  end

  describe 'a chave que os Primeiros passos guardaram e ainda não serve' do
    def em_espera(chave)
      resumo = Onboarding::Chave::Etapa.resumo(chave)
      account.update!(internal_attributes: { Onboarding::Chave::Etapa::MARCA => { 'falta' => 'sem_credito', 'espera' => resumo } })
    end

    it 'a conta segue com a da plataforma, e sem ela vale a da conta' do
      chave_da_conta('enabled' => true, 'api_key' => 'sk-da-conta')
      em_espera('sk-da-conta')
      expect(described_class.new(account: account).resolve).to include(api_key: 'sk-da-plataforma', source: :system)
      expect(described_class.new(account: account).da_conta).to include(api_key: 'sk-da-conta', source: :hook)

      InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
      expect(described_class.new(account: account).resolve).to include(api_key: 'sk-da-conta', source: :hook)
    end

    it 'trocada por outra em Configurações, vale a nova' do
      chave_da_conta('enabled' => true, 'api_key' => 'sk-outra')
      em_espera('sk-da-conta')
      expect(described_class.new(account: account).resolve).to include(api_key: 'sk-outra', source: :hook)
    end

    it 'desligada pela conta, não volta para a da plataforma' do
      chave_da_conta('enabled' => false, 'api_key' => 'sk-da-conta')
      em_espera('sk-da-conta')
      expect(described_class.new(account: account).resolve).to be_nil
    end
  end
end
