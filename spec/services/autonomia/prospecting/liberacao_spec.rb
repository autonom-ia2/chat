require 'rails_helper'

# #3912, decisão 2: a marca da Prospecção é a liberação sem cobrança, espelhada no plano, como a da Cotação.
RSpec.describe Autonomia::Prospecting::Liberacao do
  let(:account) { create(:account) }
  let(:config) { Autonomia::Prospecting::Config }

  def plano = Autonomia::PlanoDeAgente.de(account, 'prospeccao')

  it 'ligar: a marca e o plano liberado (nasce com o preço de hoje e sem começo)' do
    described_class.mudar!(account, true)

    expect(config.marca?(account.reload)).to be(true)
    expect(plano).to have_attributes(liberado: true, origem: 'super_admin', preco_mensal_centavos: 4_700, gratis_desde: nil)
  end

  it 'tirar com plano: a marca sai e o plano deixa de ser liberado; a conta passa a seguir o plano' do
    described_class.mudar!(account, true)
    described_class.mudar!(account, false)

    expect(config.marca?(account.reload)).to be(false)
    expect(plano.liberado?).to be(false)
  end

  it 'tirar sem plano: só a marca sai, nenhum plano nasce' do
    config.enable_for!(account)
    described_class.mudar!(account, false)

    expect(config.marca?(account.reload)).to be(false)
    expect(plano).to be_nil
  end

  it 'o plano da oferta ganha a liberação, sem mudar o preço gravado' do
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'prospeccao', origem: 'oferta', gratis_desde: Time.current)
    described_class.mudar!(account, true)

    expect(plano).to have_attributes(liberado: true, origem: 'oferta', preco_mensal_centavos: 4_700)
  end
end
