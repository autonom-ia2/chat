require 'rails_helper'

# #3273 (T17): a base oficial do Seguro Auto Justos, lida pelo mesmo leitor e divisor de blocos que a semeadura usa
# (`Base.arquivos`, `Base.blocos`). A versão da Universal intocada já é conferida em `base_por_modelo_spec.rb`.
RSpec.describe Autonomia::Agents::Contratados::Base do
  let(:arquivos) { described_class.arquivos(described_class.pasta('seguro_auto_justos')) }
  let(:textos) { arquivos.to_h { |arquivo| [arquivo.basename.to_s, arquivo.read(encoding: 'UTF-8')] } }
  let(:blocos) { textos.values.flat_map { |texto| described_class.blocos(texto) } }
  let(:base_inteira) { textos.values.join("\n") }
  let(:digitos) { ('0'..'9').to_a }

  def blocos_com_titulo(trecho)
    blocos.select { |bloco| bloco.lines.first.downcase.include?(trecho) }
  end

  it 'os três arquivos viram um bloco por ###' do
    expect(textos.keys).to eq(%w[como_funciona.md condicoes_gerais.md material_de_venda.md])
    textos.each do |nome, texto|
      titulos = texto.each_line.count { |linha| linha.start_with?('### ') }
      expect(described_class.blocos(texto).size).to eq(titulos), nome
    end
    expect(blocos).to all(start_with('### '))
  end

  it 'cada bloco tem até 6000 caracteres' do
    expect(blocos.map(&:size)).to all(be <= 6000)
  end

  it 'a 1ª linha de cada arquivo é o comentário de fonte' do
    textos.each do |nome, texto|
      primeira = texto.lines.first.strip
      expect(primeira.start_with?('<!-- fonte:') && primeira.end_with?('-->')).to be(true), nome
    end
  end

  it 'sem "1 por mês" na assistência 24h nem a redação ambígua de usos da CG' do
    assistencia = blocos_com_titulo('24h')
    expect(assistencia).not_to be_empty
    ['1 por mês', 'um por mês', 'um evento por mês', 'uma vez por mês', 'única vez por vigência',
     'próxima renovação mensal'].each do |frase|
      expect(assistencia.none? { |bloco| bloco.downcase.include?(frase) }).to be(true), frase
    end
    expect(base_inteira.downcase).not_to include('evento por mês')
  end

  it 'sem telefone de SAC, ouvidoria ou central' do
    ['0800', '237 1367', '2371367', '591 2259', '5912259', '5468 6735', '54686735'].each do |telefone|
      expect(base_inteira).not_to include(telefone)
    end
  end

  it 'sem "Reclame Aqui" seguido de número nem selo de reputação' do
    restos = base_inteira.downcase.split('reclame aqui').drop(1)
    expect(restos).not_to be_empty
    expect(restos.none? { |resto| resto.lstrip.start_with?(*digitos) }).to be(true)
    expect(base_inteira).not_to include('RA1000')
  end

  it 'sem a restrição de "1 carro" no Pix Automático' do
    pix = blocos.select { |bloco| bloco.downcase.include?('pix') }
    expect(pix).not_to be_empty
    ['1 carro', 'um carro', '1 veículo', 'um veículo'].each do |frase|
      expect(pix.none? { |bloco| bloco.downcase.include?(frase) }).to be(true), frase
    end
  end
end
