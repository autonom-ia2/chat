require 'rails_helper'

# #3967: a base oficial do Seguro Garantia Akad, lida pelo mesmo leitor e divisor de blocos que a semeadura usa.
RSpec.describe Autonomia::Agents::Contratados::Base do
  let(:arquivos) { described_class.arquivos(described_class.pasta('seguro_garantia_akad')) }
  let(:textos) { arquivos.to_h { |arquivo| [arquivo.basename.to_s, arquivo.read(encoding: 'UTF-8')] } }
  let(:blocos) { textos.values.flat_map { |texto| described_class.blocos(texto) } }

  def bloco(titulo)
    blocos.find { |texto| texto.start_with?("### #{titulo}") }
  end

  it 'a 1ª linha de cada arquivo é o comentário de fonte, e depois dela só há blocos' do
    expect(textos.keys).to eq(%w[como_funciona.md condicoes_da_apolice.md])
    textos.each do |nome, texto|
      primeira, *resto = texto.split("\n### ", 2).first.lines
      expect(primeira.start_with?('<!-- fonte:') && primeira.strip.end_with?('-->')).to be(true), nome
      expect(resto.all? { |linha| linha.strip.empty? }).to be(true), nome
    end
  end

  it 'cada bloco tem título, a fonte dele, corpo e até 6000 caracteres' do
    expect(blocos).to all(start_with('### '))
    expect(blocos).to all(include("\nFonte: "))
    expect(blocos).to all(include("\n- "))
    expect(blocos.map(&:size)).to all(be <= 6000)
  end

  # Quem decide é a seguradora, e o critério dela não sai na conversa: a base também não pode trazer.
  it 'não diz critério de aprovação nem promete que vai dar certo' do
    expect(bloco('MEI ou empresa nova consegue contratar?')).to include('Não explique critério, porte, tempo de empresa nem motivo da análise.')
    expect(blocos.join("\n").downcase).not_to include('5 anos', 'cinco anos', 'limite de crédito', 'aprovação garantida')
  end

  # A apólice segue valendo sem o boleto pago (cláusula 8.2); dizer que ela cai é errado para as quatro garantias.
  it 'boleto atrasado não cancela a garantia' do
    expect(bloco('O que acontece se eu não pagar o boleto?')).to include('Não pagar não cancela a garantia.')
  end

  it 'cancelar depois de emitida é com a equipe, sem prometer devolução' do
    ['Cancelamento e devolução: licitação e contrato com órgão público', 'Cancelamento e devolução: contrato entre empresas'].each do |titulo|
      expect(bloco(titulo)).to include('pedido de cancelamento é com a equipe. Não prometa devolução, valor nem prazo.')
    end
    expect(bloco('Cancelamento e devolução: recurso trabalhista')).to include('Não há rescisão desta apólice')
  end
end
