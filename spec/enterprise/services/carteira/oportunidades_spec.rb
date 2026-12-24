require 'rails_helper'

# #4144 — as oportunidades da empresa (o cadastro de empresas é do Enterprise). Tudo fictício.
RSpec.describe Carteira::Oportunidades do
  let(:account) { conta_com_carteira }
  let(:hoje) { Carteira::Selo.hoje(account) }
  let(:padaria) { create(:company, account: account, name: 'Padaria Exemplo') }

  def cliente(nome, *seguros)
    create(:contact, :with_email, account: account, name: nome, contact_type: :customer).tap do |pessoa|
      seguros.each { |tipo, campos| criar_apolice(pessoa, tipo: tipo, fim_vigencia: hoje + 90, **campos.to_h) }
    end
  end

  def do_grupo(id)
    account.contacts.where(ActiveRecord::Base.sanitize_sql_array([described_class::GRUPOS.fetch(id), described_class.cortes(account)])).pluck(:name)
  end

  it 'o auto da empresa não vira oportunidade da pessoa: vira da empresa' do
    cliente('Cuida da frota', ['auto', { company: padaria }])

    expect(do_grupo('auto_sem_residencial')).to be_empty
    expect(do_grupo('empresa_auto_sem_empresarial')).to eq(['Cuida da frota'])
  end

  it 'a empresa que tem o outro seguro com outra pessoa de contato fica de fora' do
    cliente('Cuida da frota', ['auto', { company: padaria }])
    cliente('Cuida da loja', ['empresarial', { company: padaria }])

    expect(do_grupo('empresa_auto_sem_empresarial')).to be_empty
    expect(do_grupo('empresarial_sem_vida')).to eq(['Cuida da loja'])
  end

  it 'o empresarial sem empresa ligada também é de uma empresa' do
    cliente('Loja sem cadastro', ['empresarial', {}])
    cliente('Loja com vida', ['empresarial', {}], ['vida', {}])

    expect(do_grupo('empresarial_sem_vida')).to eq(['Loja sem cadastro'])
  end
end
