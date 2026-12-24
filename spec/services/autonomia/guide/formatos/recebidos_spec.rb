require 'rails_helper'

# O que a chamada entrega aos parâmetros do método chamado (#4167).
RSpec.describe Autonomia::Guide::Formatos::Recebidos do
  let(:filtros) { Autonomia::Guide::Formatos::Filtros }

  def definicao(codigo)
    Prism.parse(codigo).value.statements.body.first
  end

  def recebidos(metodo, chamada)
    escopo = filtros::Escopo.new(Carteira::Renovacao::SalvarAjustes, {})
    described_class.por_nome(definicao(metodo), described_class.da_chamada(definicao(chamada), escopo))
  end

  it 'liga o splat e os parâmetros por posição ao que foi passado', :aggregate_failures do
    expect(recebidos('def corpo(*campos); end', 'corpo(*ONDE)')).to eq(campos: %w[funilId etapaId])
    expect(recebidos('def corpo(*campos); end', 'corpo(:motivo, :texto)')).to eq(campos: %w[motivo texto])
    expect(recebidos('def corpo(um, dois = nil, *resto); end', 'corpo(:a, :b, :c)')).to eq(um: 'a', resto: %w[c])
  end

  it 'deixa o opcional sem valor, que o Espiao resolve por tipo de canal' do
    expect(recebidos('def permitidos(atributos = []); end', 'permitidos(ONDE)')).to eq({})
  end

  it 'chamada sem argumento é lista vazia, e não "não sei"' do
    expect(recebidos('def corpo(*campos); end', 'corpo')).to eq(campos: [])
  end

  it 'o que não se sabe fica sem valor, e o formato sai parcial', :aggregate_failures do
    expect(recebidos('def corpo(*campos); end', 'corpo(*calculados)')).to eq({})
    expect(recebidos('def corpo(*campos, modo:); end', 'corpo(:a, modo: :b)')).to eq({})
  end
end
