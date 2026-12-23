require 'rails_helper'

# A sessão de voz do Guia (#4086): uma aberta por pessoa, em qualquer conta, e o que sobra quando algo é apagado.
RSpec.describe Autonomia::Guide::SessaoDeVoz do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  def sessao(**atributos)
    described_class.create!({ account: account, user: user, sessao_id: SecureRandom.uuid, modelo: 'gpt-live-1.2', origem_da_chave: 'hook',
                              batimento_em: Time.current }.merge(atributos))
  end

  it 'não deixa a mesma pessoa ter duas abertas, nem em outra conta' do
    sessao
    expect { sessao(account: create(:account)) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'deixa a nova assumir enquanto a antiga ainda se encerra' do
    sessao(status: described_class::ENCERRANDO)
    expect { sessao }.to change(described_class.abertas, :count).by(1)
  end

  it 'guarda o custo quando a pessoa apaga a conversa escrita', :aggregate_failures do
    conversa = Autonomia::Guide::Conversa.create!(account: account, user: user, titulo: 'Funil')
    aberta = sessao(conversa: conversa, custo: 0.05)
    conversa.destroy!

    expect(aberta.reload.conversation_id).to be_nil
    expect(aberta.custo).to eq(BigDecimal('0.05'))
  end
end
