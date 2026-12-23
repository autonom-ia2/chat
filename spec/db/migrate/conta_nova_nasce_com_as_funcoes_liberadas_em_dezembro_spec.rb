require 'rails_helper'
require Rails.root.join('db/migrate/20261223141900_conta_nova_nasce_com_as_funcoes_liberadas_em_dezembro.rb')

# Conta nova nasce com as 48 funções liberadas em 23/12/2026. Só o padrão das contas novas
# (ACCOUNT_LEVEL_FEATURE_DEFAULTS) muda. A conta nova é criada pelo cadastro (AccountBuilder), com o provisionamento do
# fork ligado, como em produção: o número fixo da coluna `feature_flags` não pode apagar as três que moram nela.
RSpec.describe ContaNovaNasceComAsFuncoesLiberadasEmDezembro do
  let(:features) { described_class::FEATURES }
  let(:de_fora) { %w[agente_seguro_garantia_akad last_message_sort captain_classifier conversation_monitors] }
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

  # Como está em produção antes da migration: a lista do features.yml gravada com as 48 desligadas.
  before do
    allow(Account::SignUpEmailValidationService).to receive(:new).and_return(validation_service)
    config.value = Featurable::FEATURE_LIST.map do |feature|
      feature.merge('enabled' => features.exclude?(feature['name']) && feature['enabled'])
    end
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

  def ligadas_no_padrao(nomes)
    padroes.select { |item| nomes.include?(item['name']) && item['enabled'] }.pluck('name')
  end

  def outros
    padroes.reject { |item| features.include?(item['name']) }.map(&:to_h)
  end

  it 'são 48, ligadas no features.yml, sem as que ainda não estão prontas', :aggregate_failures do
    yml = Featurable::FEATURE_LIST.select { |item| features.include?(item['name']) }
    expect(yml.size).to eq(48)
    expect(yml.pluck('enabled')).to all(be(true))
    expect(features & de_fora).to be_empty
  end

  it 'liga o padrão das 48 e preserva os outros', :aggregate_failures do
    antes = outros
    expect(ligadas_no_padrao(features)).to be_empty

    described_class.new.up

    expect(ligadas_no_padrao(features)).to match_array(features)
    expect(ligadas_no_padrao(de_fora)).to be_empty
    expect(outros).to eq(antes)
  end

  it 'conta criada pelo cadastro nasce com as 48, sem as de fora nem as internas do Chatwoot', :aggregate_failures do
    described_class.new.up

    conta = conta_nova
    expect(features.reject { |feature| conta.feature_enabled?(feature) }).to be_empty
    internas = Autonomia::AccountProvisioningDefaults::CHATWOOT_INTERNAL_FEATURES & padroes.reject { |item| item['enabled'] }.pluck('name')
    expect((de_fora + internas).select { |feature| conta.feature_enabled?(feature) }).to be_empty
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

    expect(ligadas_no_padrao(features)).to be_empty
    expect(outros).to eq(antes)
    expect(features.reject { |feature| conta.reload.feature_enabled?(feature) }).to be_empty
  end
end
