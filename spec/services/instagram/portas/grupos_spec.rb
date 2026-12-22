require 'rails_helper'

RSpec.describe Instagram::Portas::Grupos do
  def grupo(textos, locale: 'default', payload: 'x')
    { 'locale' => locale, 'call_to_actions' => textos.map { |texto| { 'question' => texto, 'payload' => payload } } }
  end

  it 'entende a leitura da Meta, com e sem a chave ice_breakers', :aggregate_failures do
    expect(described_class.da_leitura({ 'data' => [grupo(['Oi?'])] })).to eq([grupo(['Oi?'])])
    expect(described_class.da_leitura({ 'data' => [{ 'ice_breakers' => [grupo(['Oi?'])] }] })).to eq([grupo(['Oi?'])])
    expect(described_class.da_leitura({ 'data' => [] })).to eq([])
    expect(described_class.da_leitura({ 'data' => [{ 'ice_breakers' => [] }] })).to eq([])
  end

  # Sem entender, para quem chama é como não ter lido: nada é publicado por cima.
  it 'formato desconhecido é nil, nunca lista vazia', :aggregate_failures do
    [nil, {}, { 'data' => 'x' }, { 'data' => ['x'] }, { 'data' => [{ 'locale' => 'default' }] },
     { 'data' => [{ 'ice_breakers' => ['x'] }] }].each do |data|
      expect(described_class.da_leitura(data)).to be_nil
    end
  end

  it 'mostra o texto do idioma padrão e reconhece as nossas', :aggregate_failures do
    nossas = described_class.de(['Tem vaga?', 'Quanto custa?'])

    expect(described_class.textos([grupo(['Hi?'], locale: 'en_US'), grupo([' Oi  aí? '])])).to eq(['Oi aí?'])
    expect(described_class.textos([grupo(['Hi?'], locale: 'en_US')])).to eq(['Hi?'])
    expect(described_class.textos(nil)).to eq([])
    expect(described_class.textos(nossas)).to eq(['Tem vaga?', 'Quanto custa?'])
    expect(described_class.nossos?(nossas)).to be(true)
    expect(described_class.nossos?([grupo(['Oi?'])])).to be(false)
    expect(described_class.nossos?([])).to be(false)
  end
end
