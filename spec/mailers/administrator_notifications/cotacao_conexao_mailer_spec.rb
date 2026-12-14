require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

# #3736: o que a equipe recebe quando a Cotação cai por causa nossa, e quando volta.
RSpec.describe AdministratorNotifications::CotacaoConexaoMailer do
  include_context 'with smtp config'

  let(:account) { create(:account, name: 'Corretora <Exemplo>', locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo') }
  let(:connection) do
    Autonomia::Insurance::Connection.create!(account: account, username: 'login.da.corretora@exemplo.com', password: 'senha-secreta')
  end
  let(:aviso) { { 'fora_desde' => '2026-12-11T11:05:00Z', 'causa' => 'integration_outdated', 'avisado_em' => '2026-12-11T11:05:01Z' } }

  before { enable_test_encryption! }

  around do |example|
    with_modified_env('WHATSAPP_CONNECTION_HELP_EMAIL' => 'suporte@exemplo.com', 'FRONTEND_URL' => 'https://painel.example') { example.run }
  end

  def corpo(mail)
    mail.body.decoded.force_encoding('UTF-8')
  end

  it 'a queda leva a conta, a causa, desde quando e o link da conexão, para o endereço da equipe' do
    mail = described_class.with(account: account).caiu(account, aviso).deliver_now

    expect(mail.to).to eq(['suporte@exemplo.com'])
    expect(mail.subject).to eq("Cotação fora do ar por causa nossa: conta #{account.id} (Corretora <Exemplo>)")
    expect(corpo(mail)).to include("Conta: #{account.id}, Corretora &lt;Exemplo&gt;", 'Causa: integration_outdated',
                                   'Fora desde: 11/12/2026 08:05 (America/Sao_Paulo)',
                                   "https://painel.example/app/accounts/#{account.id}/autonomia/insurance/connections",
                                   "https://painel.example/super_admin/accounts/#{account.id}")
  end

  it 'nunca leva o login nem a senha da corretora' do
    texto = corpo(described_class.with(account: account).caiu(account, aviso).deliver_now)

    expect(texto).not_to include('login.da.corretora', 'senha-secreta', connection.username_hint)
  end

  it 'a volta tem assunto próprio' do
    mail = described_class.with(account: account).voltou(account, aviso).deliver_now

    expect(mail.subject).to eq("Cotação voltou: conta #{account.id} (Corretora <Exemplo>)")
    expect(corpo(mail)).to include('Estava fora desde: 11/12/2026 08:05 (America/Sao_Paulo)')
  end

  it 'sem endereço da equipe, não monta e-mail' do
    with_modified_env('WHATSAPP_CONNECTION_HELP_EMAIL' => '') do
      expect(described_class.with(account: account).caiu(account, aviso).deliver_now).to be_nil
    end
  end
end
