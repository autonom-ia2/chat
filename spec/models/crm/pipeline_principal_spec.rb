require 'rails_helper'

# Um funil principal por conta (#4255): a tela cria todo funil pedindo para ser o principal, e o servidor não deixa o novo
# tomar o lugar do que já existe.
RSpec.describe Crm::Pipeline do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def funil(nome, **atributos) = account.crm_pipelines.create!(name: nome, created_by: admin, is_default: true, **atributos)
  def principais = account.crm_pipelines.active.where(is_default: true).order(:id).pluck(:name)

  it 'o primeiro funil da conta é o principal, e os seguintes não' do
    funil('Vendas')
    segundo = funil('Suporte')

    expect(segundo.is_default).to be(false)
    expect(principais).to eq(['Vendas'])
  end

  it 'o principal de outra conta não conta' do
    create(:account).crm_pipelines.create!(name: 'De fora', is_default: true)

    expect(funil('Vendas').is_default).to be(true)
  end

  it 'marcar outro como principal desmarca o anterior' do
    vendas = funil('Vendas')
    suporte = funil('Suporte')

    suporte.update!(is_default: true)

    expect(principais).to eq(['Suporte'])
    expect(vendas.reload.is_default).to be(false)
  end

  it 'restaurar um funil que era principal não toma o lugar do atual' do
    vendas = funil('Vendas')
    suporte = funil('Suporte')
    vendas.archived!
    suporte.update!(is_default: true)

    vendas.reload.active!

    expect(principais).to eq(['Suporte'])
  end

  context 'com a conta antiga, que tem dois principais' do
    let!(:vendas) { funil('Vendas') }
    let!(:suporte) { funil('Suporte').tap { |novo| novo.update_columns(is_default: true) } } # rubocop:disable Rails/SkipsModelValidations

    it 'mexer em outra coisa não muda quem é principal' do
      suporte.reload.update!(name: 'Suporte novo', is_default: true)

      expect(principais).to eq(['Vendas', 'Suporte novo'])
    end

    it 'arquivar um deles não pede outro principal' do
      expect(suporte.reload.motivo_para_nao_arquivar).to be_nil
      expect(vendas.reload.motivo_para_nao_arquivar).to be_nil
    end

    it 'marcar um terceiro deixa só ele' do
      funil('Pós-venda').update!(is_default: true)

      expect(principais).to eq(['Pós-venda'])
    end
  end
end
