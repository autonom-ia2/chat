require 'rails_helper'

# #3912, decisão 2: a marca da Prospecção é a liberação sem cobrança, espelhada no plano, como a da Cotação.
RSpec.describe Autonomia::Prospecting::Liberacao do
  let(:account) { create(:account) }
  let(:config) { Autonomia::Prospecting::Config }

  def plano = Autonomia::PlanoDeAgente.de(account, 'prospeccao')

  def legado
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'prospeccao', origem: 'legado', liberado: true, gratis_desde: nil,
                                       preco: Autonomia::PrecosDosAgentes.padrao_de('prospeccao'))
  end

  it 'ligar sem plano: só a marca, nenhum plano nasce (a marca já é a liberação)' do
    described_class.mudar!(account, true)

    expect(config.marca?(account.reload)).to be(true)
    expect(plano).to be_nil
    expect(Autonomia::Agents::Contratados::Gratis.estado(account, 'prospeccao').situacao).to eq('liberado')
  end

  it 'tirar sem plano: a marca sai e a Prospecção sai da conta, como antes' do
    config.enable_for!(account)
    expect(described_class.sai_ao_tirar?(account)).to be(true)
    described_class.mudar!(account, false)

    expect(config.enabled?(account.reload)).to be(false)
    expect(plano).to be_nil
  end

  it 'tirar com o plano das contas atuais (sem aceite): o plano sai junto, e a Prospecção sai da conta' do
    config.enable_for!(account)
    legado
    expect(described_class.sai_ao_tirar?(account)).to be(true)

    described_class.mudar!(account, false)

    expect(config.marca?(account.reload)).to be(false)
    expect(plano).to be_nil
    expect(config.enabled?(account)).to be(false)
  end

  it 'tirar com o plano que começou de verdade: só a liberação sai, e a conta passa a seguir o plano' do
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'prospeccao', origem: 'oferta', gratis_desde: Time.current)
    described_class.mudar!(account, true)
    expect(described_class.sai_ao_tirar?(account)).to be(false)

    described_class.mudar!(account, false)

    expect(plano).to have_attributes(liberado: false, origem: 'oferta')
    expect(config.enabled?(account.reload)).to be(true)
  end

  it 'o plano da oferta ganha a liberação, sem mudar o preço gravado' do
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'prospeccao', origem: 'oferta', gratis_desde: Time.current)
    described_class.mudar!(account, true)

    expect(plano).to have_attributes(liberado: true, origem: 'oferta', preco_mensal_centavos: 4_700)
  end
end
