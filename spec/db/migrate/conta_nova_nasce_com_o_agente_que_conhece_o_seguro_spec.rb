require 'rails_helper'
require Rails.root.join('db/migrate/20261223183651_conta_nova_nasce_com_o_agente_que_conhece_o_seguro.rb')

# #4066: conta nova nasce com o agente que conhece o seguro (decisão do Rodrigo, 23/12/2026). Só o padrão das contas novas
# (ACCOUNT_LEVEL_FEATURE_DEFAULTS) muda. A conta nova é criada pelo cadastro (AccountBuilder), com o provisionamento do
# fork ligado, como em produção: a flag é interna (`chatwoot_internal`), e ele não pode apagá-la.
RSpec.describe ContaNovaNasceComOAgenteQueConheceOSeguro do
  let(:feature) { 'agente_conhece_seguro' }
  let(:colunas) { %w[feature_flags feature_flags_ext_1 feature_flags_ext_2 feature_flags_ext_3] }
  let(:config) { InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS') }
  let(:validation_service) { instance_double(Account::SignUpEmailValidationService, perform: true) }

  around do |example|
    verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    with_modified_env(AUTONOMIA_ACCOUNT_DEFAULTS_ENABLED: 'true', AUTONOMIA_DEFAULT_ACCOUNT_USER_ID: '-1') { example.run }
  ensure
    ActiveRecord::Migration.verbose = verbose
  end

  # Como está em produção antes da migration: a lista do features.yml gravada com a flag desligada.
  before do
    allow(Account::SignUpEmailValidationService).to receive(:new).and_return(validation_service)
    config.value = Featurable::FEATURE_LIST.map { |item| item['name'] == feature ? item.merge('enabled' => false) : item }
    config.save!
    GlobalConfig.clear_cache
  end

  def conta_nova
    AccountBuilder.new(account_name: 'Conta nova', email: "dona-#{SecureRandom.hex(4)}@example.com",
                       user_full_name: 'Dona', user_password: 'Senha-de-teste-1!', confirmed: true).perform.last.reload
  end

  def padroes
    InstallationConfig.find_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').value
  end

  def padrao
    padroes.find { |item| item['name'] == feature }['enabled']
  end

  def outros
    padroes.reject { |item| item['name'] == feature }.map(&:to_h)
  end

  it 'é só esta flag, ligada no features.yml' do
    expect(described_class::FEATURES).to eq([feature])
    expect(Featurable::FEATURE_LIST.find { |item| item['name'] == feature }['enabled']).to be(true)
  end

  it 'liga o padrão e preserva os outros', :aggregate_failures do
    antes = outros
    expect(padrao).to be(false)

    described_class.new.up

    expect(padrao).to be(true)
    expect(outros).to eq(antes)
  end

  it 'conta criada pelo cadastro nasce com ela, que só vale no nicho seguros', :aggregate_failures do
    ferramenta = Autonomia::Agents::Tools::Native::SegurosDoCliente
    expect(conta_nova.feature_enabled?(feature)).to be(false)

    described_class.new.up

    conta = conta_nova
    expect(conta.feature_enabled?(feature)).to be(true)
    expect(ferramenta.ligada?(sem_a_carteira!(conta))).to be(false)
    expect(ferramenta.ligada?(com_a_carteira!(conta))).to be(true)
  end

  it 'não mexe nas contas existentes' do
    conta = create(:account)
    antes = conta.reload.attributes.slice(*colunas)

    described_class.new.up

    expect(conta.reload.attributes.slice(*colunas)).to eq(antes)
  end

  it 'down volta só o padrão das contas novas', :aggregate_failures do
    antes = outros
    described_class.new.up
    conta = conta_nova

    described_class.new.down

    expect(padrao).to be(false)
    expect(outros).to eq(antes)
    expect(conta.reload.feature_enabled?(feature)).to be(true)
  end
end
