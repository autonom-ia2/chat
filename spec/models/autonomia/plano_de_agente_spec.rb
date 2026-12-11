require 'rails_helper'

# #3719, decisão 1: o preço, a moeda e os dias gravados no começo não mudam; o começo dos dias grátis só é preenchido
# uma vez; a liberação leva a data.
RSpec.describe Autonomia::PlanoDeAgente do
  let(:account) { create(:account) }

  def plano(**mudancas)
    described_class.create!({ account: account, agente: 'seguro_auto_justos', preco_mensal_centavos: 19_700, moeda: 'BRL',
                              dias_gratis: 7, origem: 'contratacao' }.merge(mudancas))
  end

  it 'um plano só por conta e agente' do
    plano
    expect { plano }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { plano(agente: 'agente_de_cotacao') }.not_to raise_error
  end

  it 'recusa agente e origem fora da lista' do
    expect { plano(agente: 'outro') }.to raise_error(ActiveRecord::RecordInvalid)
    expect { plano(origem: 'outra') }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'preço, moeda, dias, conta e agente gravados não mudam' do
    gravado = plano
    expect(gravado.update(preco_mensal_centavos: 29_900)).to be(false)
    expect(gravado.reload.update(dias_gratis: 14)).to be(false)
    expect(gravado.reload.update(moeda: 'USD')).to be(false)
    expect(gravado.reload.update(agente: 'agente_de_cotacao')).to be(false)
    expect(gravado.reload).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7, moeda: 'BRL')
  end

  it 'o começo dos dias grátis vai de vazio para uma data, e dali não muda' do
    gravado = plano
    comeco = Time.zone.local(2026, 12, 1, 10)
    expect(gravado.update(gratis_desde: comeco)).to be(true)
    expect(gravado.update(gratis_desde: comeco + 1.day)).to be(false)
    expect(gravado.reload.gratis_desde).to eq(comeco)
  end

  it 'a liberação carimba quando foi ligada e apaga a data ao desligar' do
    gravado = plano(liberado: true)
    expect(gravado.liberado_em).to be_present

    gravado.update!(liberado: false)
    expect(gravado.liberado_em).to be_nil
  end
end
