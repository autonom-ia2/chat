require 'rails_helper'

# #3273 (T17): a base oficial do Seguro Auto Justos, lida pelo mesmo leitor e divisor de blocos que a semeadura usa
# (`Base.arquivos`, `Base.blocos`). A versão da Universal intocada já é conferida em `base_por_modelo_spec.rb`.
RSpec.describe Autonomia::Agents::Contratados::Base do
  let(:arquivos) { described_class.arquivos(described_class.pasta('seguro_auto_justos')) }
  let(:textos) { arquivos.to_h { |arquivo| [arquivo.basename.to_s, arquivo.read(encoding: 'UTF-8')] } }
  let(:blocos) { textos.values.flat_map { |texto| described_class.blocos(texto) } }
  let(:base_inteira) { textos.values.join("\n") }
  let(:digitos) { ('0'..'9').to_a }

  def so_digitos?(trecho)
    trecho.each_char.all? { |caractere| digitos.include?(caractere) }
  end

  # "(11)": parêntese, dois dígitos e parêntese (DDD de telefone), procurado caractere a caractere.
  def ddd_entre_parenteses?(texto)
    texto.each_char.with_index.any? do |caractere, indice|
      caractere == '(' && texto[indice + 3] == ')' && so_digitos?(texto[indice + 1, 2])
    end
  end

  it 'os três arquivos têm só o comentário de fonte e linhas em branco antes do primeiro ###' do
    expect(textos.keys).to eq(%w[como_funciona.md condicoes_gerais.md material_de_venda.md])
    textos.each do |nome, texto|
      antes = texto.split("\n### ", 2).first.lines
      expect(antes.first.start_with?('<!-- fonte:')).to be(true), nome
      expect(antes.drop(1).all? { |linha| linha.strip.empty? }).to be(true), nome
    end
  end

  it 'todo bloco começa por ### e tem corpo além do título' do
    expect(blocos).to all(start_with('### '))
    expect(blocos.reject { |bloco| bloco.lines.drop(1).any? { |linha| !linha.strip.empty? } }).to be_empty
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

  it 'a assistência 24h não afirma limite por mês, nem para mais nem para menos' do
    assistencia = blocos.select { |bloco| bloco.downcase.include?('24h') }
    expect(assistencia).not_to be_empty
    ['1 por mês', 'um por mês', 'evento por mês', 'sem limite por mês', 'única vez por vigência',
     'próxima renovação mensal'].each do |frase|
      expect(assistencia.none? { |bloco| bloco.downcase.include?(frase) }).to be(true), frase
    end
    ['sem limite por mês', 'sem limite mensal'].each do |frase|
      expect(blocos.none? { |bloco| bloco.downcase.include?(frase) }).to be(true), frase
    end
    expect(base_inteira.downcase).not_to include('evento por mês')
  end

  # #3283: a base dizia "10% de desconto" seco e que o desconto por dirigir bem "é do plano mensal"; o agente repetia os dois.
  it 'o desconto do à vista é aproximado e a resposta sobre direção não aponta para o mensal', :aggregate_failures do
    ['à vista (10%', 'sai 10% mais barato', 'com 10% de desconto', 'Desconto de 10%', 'Pagamento: 10%', 'é do plano mensal',
     'existe no mensal', 'Desconto na mensalidade pela nota'].each do |frase|
      expect(base_inteira).not_to include(frase)
    end
    expect(base_inteira).to include('cerca de 10% de desconto', 'cerca de 10% de desconto à vista (o valor certo sai na cotação)')
  end

  # #3285: a franquia da perda total sem a apólice e a cobertura provisória sem a vistoria viravam meia resposta.
  it 'a franquia da perda total remete à apólice e a cobertura provisória traz a vistoria no prazo', :aggregate_failures do
    expect(base_inteira).not_to include('a Justos diz que não cobra franquia.')
    expect(base_inteira).to include('a Justos diz que não cobra franquia; mesmo assim, vale o que estiver na apólice do cliente.',
                                    'Essa proteção depende de cumprir os passos no prazo: a vistoria precisa ser iniciada em até 72 horas')
  end

  # Procurar qualquer sequência longa de dígitos pegaria os números de artigo da central (14 dígitos), o processo SUSEP
  # e datas; por isso a busca é pelos prefixos de central telefônica, pelo DDD entre parênteses e pelos números conhecidos.
  it 'sem telefone de SAC, ouvidoria ou central' do
    ['0800', '3003', '4004', '237 1367', '591 2259', '5468 6735'].each do |telefone|
      expect(base_inteira).not_to include(telefone)
    end
    expect(ddd_entre_parenteses?(base_inteira)).to be(false)
  end

  it 'bloco que fala do Reclame Aqui não tem nenhum número' do
    reputacao = blocos.select { |bloco| bloco.downcase.include?('reclame aqui') }
    expect(reputacao).not_to be_empty
    expect(reputacao.none? { |bloco| bloco.each_char.any? { |caractere| digitos.include?(caractere) } }).to be(true)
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
