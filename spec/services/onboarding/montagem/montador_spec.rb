require 'rails_helper'

# #4087 (5.1 e 5.4): a montagem grava de verdade, e montar de novo corrige sem repetir.
RSpec.describe Onboarding::Montagem::Montador do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:empresa) { { 'nome' => 'Pneus Sul', 'cidade' => 'Curitiba', 'uf' => 'PR' } }
  let(:proposta) { Onboarding::Montagem::Proposta.padrao(empresa) }

  def montar(com = proposta)
    described_class.new(account: account, user: user, empresa: empresa, proposta: com).perform
  end

  it 'cria o funil, as etiquetas e o agente em rascunho, com o horário na instrução' do
    montado = montar

    expect(montado.funil.stages.order(:position).pluck(:name)).to eq(proposta['funil']['etapas'].pluck('nome'))
    expect(montado.funil.stages.order(:position).last).to have_attributes(win_probability: 100)
    expect(account.labels.count).to eq(2)
    expect(montado.agente).to have_attributes(status: 'draft', enabled: false, name: proposta['agente']['nome'])
    expect(montado.agente.instruction).to include('Pneus Sul', 'Curitiba, PR', '09:00')
  end

  it 'a correção muda o que está montado, sem criar outro' do
    antes = montar
    primeira = antes.funil.stages.order(:position).first
    nova = proposta.deep_dup
    nova['funil']['etapas'] = [{ 'nome' => 'Pediu preço', 'quando' => 'x' }, *nova['funil']['etapas'].drop(2)]
    nova['etiquetas'] = [{ 'nome' => 'Pneu novo', 'quando' => 'Quer comprar pneu', 'exemplo' => 'Tem?' }]
    nova['agente']['nome'] = 'Lu'

    depois = montar(nova)

    expect(depois.funil.id).to eq(antes.funil.id)
    expect(primeira.reload.name).to eq('Pediu preço')
    expect(depois.funil.stages.count).to eq(3)
    expect(account.labels.pluck(:title)).to eq(['pneu-novo'])
    expect(depois.agente).to have_attributes(id: antes.agente.id, name: 'Lu')
  end

  it 'não mexe no que a conta já tinha' do
    minha = account.labels.create!(title: described_class.titulo(proposta['etiquetas'].first['nome']), color: '#000000', show_on_sidebar: true)
    funil = account.crm_pipelines.create!(name: 'O meu funil')
    montar
    montar(proposta.merge('etiquetas' => []))

    expect(account.crm_pipelines.sole).to have_attributes(id: funil.id, name: 'O meu funil')
    expect(account.labels.sole.id).to eq(minha.id)
  end

  it 'transforma o nome no título que a etiqueta aceita' do
    expect(described_class.titulo('Pneu novo!')).to eq('pneu-novo')
    expect(described_class.titulo('Orçamento')).to eq('orçamento')
    expect(described_class.titulo('?')).to be_nil
  end
end
