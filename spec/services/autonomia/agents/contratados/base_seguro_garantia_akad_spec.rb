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
    expect(textos.keys).to eq(%w[como_funciona.md condicoes_da_apolice.md condicoes_gerais.md])
    textos.each do |nome, texto|
      primeira, *resto = texto.split("\n### ", 2).first.lines
      expect(primeira.start_with?('<!-- fonte:') && primeira.strip.end_with?('-->')).to be(true), nome
      expect(resto.all? { |linha| linha.strip.empty? }).to be(true), nome
    end
  end

  it 'cada bloco tem título, a fonte dele, corpo e até 6000 caracteres' do
    expect(blocos).to all(start_with('### '))
    expect(blocos).to all(include("\nFonte: "))
    expect(blocos.map(&:size)).to all(be <= 6000)
  end

  # Os resumos explicam em tópicos; o texto da CG reproduz a cláusula como a Akad escreveu.
  it 'os resumos vêm em tópicos' do
    resumos = textos.except('condicoes_gerais.md').values.flat_map { |texto| described_class.blocos(texto) }
    expect(resumos).to all(include("\n- "))
  end

  # #4003: a base tinha só o resumo; Universal e Justos têm o texto integral das condições, cláusula por cláusula.
  # #4021: as judiciais e o adiantamento entraram com as Condições Especiais deles. A fiscal antecipatória não tem uma própria.
  it 'traz o texto integral das Condições Gerais dos dois setores e das modalidades que o agente vende', :aggregate_failures do
    gerais = described_class.blocos(textos['condicoes_gerais.md'])
    expect(gerais).to all(start_with('### Texto da CG: '))
    {
      'setor público, Condições Gerais' => 26,
      'setor privado, Condições Gerais' => 25,
      'setor público, licitação (Licitante)' => 8,
      'setor público, contrato com órgão público' => 7,
      'setor público, recurso trabalhista (Substituição a Depósito Recursal)' => 10,
      'setor público, garantia judicial cível (Judicial)' => 10,
      'setor público, garantia judicial trabalhista (Execução Trabalhista)' => 11,
      'setor público, garantia judicial de execução fiscal (Seguro Garantia Judicial Fiscal)' => 11,
      'setor público, adiantamento de pagamento (Adiantamento de Pagamentos)' => 4,
      'setor privado, contrato entre empresas' => 6,
      'setor privado, adiantamento de pagamento (Adiantamento de Pagamentos)' => 6
    }.each do |parte, clausulas|
      numeros = gerais.filter_map do |texto|
        titulo = texto.lines.first
        titulo.split(', cláusula ', 2).last.split('.', 2).first.to_i if titulo.include?("Texto da CG: #{parte}")
      end
      expect(numeros.uniq).to eq((1..clausulas).to_a), parte
    end
    prescricao = bloco('Texto da CG: setor público, Condições Gerais, cláusula 22. Prescrição')
    expect(prescricao).to include('Os prazos prescricionais são aqueles determinados pela lei.')
    licitante = bloco('Texto da CG: setor público, licitação (Licitante), cláusula 6.')
    expect(licitante).to include('Recusa injustificada do TOMADOR adjudicatário em assinar o Contrato Principal')
    civel = bloco('Texto da CG: setor público, garantia judicial cível (Judicial), cláusula 1.')
    expect(civel).to include('de valores impostos por força de decisão judicial transitada em julgado')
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
