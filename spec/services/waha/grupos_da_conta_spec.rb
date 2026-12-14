require 'rails_helper'

# #3331 — a permissão de receber grupos do WhatsApp, por conta.
RSpec.describe Waha::GruposDaConta do
  let(:account) { create(:account, internal_attributes: { 'outra_marca' => 'fica' }) }
  let(:padrao) { { status: true, broadcast: true, channels: true, groups: true } }

  it 'nasce desligada, e sem conta também é desligada' do
    expect(described_class.ligada?(account)).to be(false)
    expect(described_class.ligada?(nil)).to be(false)
  end

  it 'liga e desliga na conta, sem apagar as outras marcas' do
    described_class.ligar!(account)
    expect(described_class.ligada?(account.reload)).to be(true)

    described_class.desligar!(account)
    expect(described_class.ligada?(account.reload)).to be(false)
    expect(account.internal_attributes['outra_marca']).to eq('fica')
  end

  it 'não apaga uma marca gravada por outro pedido depois que a conta foi lida' do
    lida_antes = Account.find(account.id)
    account.update!(internal_attributes: account.internal_attributes.merge('nova_marca' => true))

    described_class.ligar!(lida_antes)

    expect(account.reload.internal_attributes).to include('outra_marca' => 'fica', 'nova_marca' => true)
  end

  it 'ligar numa conta não liga nas outras' do
    described_class.ligar!(account)

    expect(described_class.ligada?(create(:account))).to be(false)
  end

  it 'na conta autorizada, só o filtro de grupos muda; nas outras, vale o padrão da instalação' do
    expect(described_class.ignore_da_sessao(account, padrao)).to eq(padrao)

    described_class.ligar!(account)
    expect(described_class.ignore_da_sessao(account, padrao)).to eq(padrao.merge(groups: false))
  end
end
