require 'rails_helper'

RSpec.describe Crm::MetaAds::ComentariosIa::Pedacos do
  it 'tira só a pontuação em volta de cada palavra' do
    expect(described_class.de('Custa R$ 97,00. Veja (casalume.example/mentoria)! …')).to eq(%w[Custa R$ 97,00 Veja casalume.example/mentoria …])
  end

  it 'o trecho só está inteiro quando não é parte de um número ou de uma palavra maior', :aggregate_failures do
    expect(described_class.inteiro?('Sai por R$ 97.', 'R$ 97')).to be(true)
    expect(described_class.inteiro?('12x de R$ 49,90/mês', 'R$ 49,90')).to be(true)
    expect(described_class.inteiro?('Era R$ 970, hoje R$ 97', 'R$ 97')).to be(true)
    ['Sai por R$ 970', 'Sai por R$ 97,50', 'Sai por R$ 97.000'].each { |texto| expect(described_class.inteiro?(texto, 'R$ 97')).to be(false) }
    expect(described_class.inteiro?('Sai por R$ 1.497', '497')).to be(false)
    expect(described_class.inteiro?('qualquer coisa', '')).to be(false)
  end

  it 'o endereço só está inteiro quando não continua, e o emoji ou o rótulo colado não atrapalha', :aggregate_failures do
    ['👉site.example!', 'Link:site.example', '(site.example)', 'site.example'].each do |texto|
      expect(described_class.endereco_inteiro?(texto, 'site.example')).to be(true)
    end
    ['site.example/curso', 'www.site.example', 'https://site.example', 'site.example.br', 'site.example?a=1'].each do |texto|
      expect(described_class.endereco_inteiro?(texto, 'site.example')).to be(false)
    end
  end
end
