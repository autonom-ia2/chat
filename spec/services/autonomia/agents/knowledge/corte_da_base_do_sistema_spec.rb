require 'rails_helper'

# #3570: o corte das bases do sistema (contratados e Guia). Cada trecho cabe inteiro no teto do prompt e começa pelo
# título do bloco; o bloco que cabe fica como está; o toco entra no bloco seguinte.
RSpec.describe Autonomia::Agents::Knowledge::CorteDaBaseDoSistema do
  let(:teto) { Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS }

  def frase(numero)
    "Frase número #{numero} da cláusula longa, com o texto que o cliente pergunta e o modelo precisa ler inteiro."
  end

  it 'usa o teto do prompt' do
    expect(described_class::TETO).to eq(teto)
  end

  it 'deixa o bloco que cabe no teto como está, byte a byte' do
    bloco = "### Cláusula curta\n\n#{frase(1)}\n\n#{frase(2)}\n\n#{frase(3)}"
    trechos = described_class.new("<!-- fonte -->\n\n#{bloco}\n").trechos

    expect(trechos.pluck(:text)).to eq([bloco])
    expect(trechos.first[:metadata]).to include(section_heading: 'Cláusula curta', material_type: 'secao', bloco: 0, parte: 0)
  end

  it 'corta o bloco longo em pedaços que cabem no teto, todos com o título, sem perder texto', :aggregate_failures do
    paragrafos = (1..40).map { |numero| frase(numero) }
    trechos = described_class.new("### Cláusula longa\n\n#{paragrafos.join("\n\n")}\n").trechos
    textos = trechos.pluck(:text)

    expect(textos.size).to be > 1
    expect(textos.map(&:length)).to all(be <= teto)
    expect(textos).to all(start_with("### Cláusula longa\n\n"))
    expect(paragrafos).to all(satisfy { |paragrafo| textos.any? { |texto| texto.include?(paragrafo) } })
    expect(trechos.pluck(:metadata).pluck(:parte)).to eq((0...textos.size).to_a)
    expect(trechos.pluck(:metadata).pluck(:section_heading).uniq).to eq(['Cláusula longa'])
  end

  it 'corta a lista entre dois itens, não no meio de um' do
    itens = (1..30).map { |numero| "- #{frase(numero)}" }
    textos = described_class.new("### Lista longa\n\n#{itens.join("\n")}\n").trechos.pluck(:text)

    expect(itens).to all(satisfy { |item| textos.any? { |texto| texto.include?(item) } })
  end

  it 'junta o toco ao bloco seguinte, depois do título dele, uma vez só', :aggregate_failures do
    texto = "### Toco\n\nVeja as definições:\n\n### Definições\n\n#{frase(1)}\n\n### Outro toco\n\nCurto."
    textos = described_class.new(texto).trechos.pluck(:text)

    expect(textos).to eq(["### Definições\n\nToco\n\nVeja as definições:\n\n#{frase(1)}", "### Outro toco\n\nCurto."])
  end

  it 'repete as linhas fixas em todo pedaço do bloco longo' do
    corpo = (1..40).map { |numero| "- gotchas: #{frase(numero)}" }
    texto = "### Fluxo longo\n- intent: Como faço?\n- rota: `tela_x` - `/x`\n#{corpo.join("\n")}\n- nav_target: `tela_x`\n"
    fixa = ->(linha) { linha.start_with?('- rota:', '- nav_target:') }
    textos = described_class.new(texto, fixa: fixa).trechos.pluck(:text)

    expect(textos.size).to be > 1
    expect(textos).to all(start_with("### Fluxo longo\n- rota: `tela_x` - `/x`\n- nav_target: `tela_x`\n\n"))
    expect(textos.map(&:length)).to all(be <= teto)
  end

  it 'cabe no teto mesmo com o título enorme' do
    textos = described_class.new("### #{'T' * 1497}\n\n#{frase(1)}\n").trechos.pluck(:text)

    expect(textos.map(&:length)).to all(be <= teto)
    expect(textos.join).to include(frase(1))
  end

  it 'corta as bases de verdade (contratados e Guia) dentro do teto', :aggregate_failures do
    bases = Dir[Rails.root.join('app/services/autonomia/agents/contratados/*/base/*.md')] +
            [Autonomia::Guide::Seed::KB_PATH.to_s, *Dir[Rails.root.join('lib/operator_guide/pacotes/**/guia-produto.md')]]
    bases.each do |arquivo|
      guia = File.basename(arquivo) == 'guia-produto.md'
      trechos = guia ? Autonomia::Guide::TrechosDoGuia.de(File.read(arquivo)) : described_class.new(File.read(arquivo)).trechos
      textos = trechos.pluck(:text)
      expect(textos.map(&:length).max).to be <= teto, arquivo
      next unless guia

      # O código do Guia lê a rota e o botão do próprio trecho (FluxosDaTela, Chat#resolve_navigation).
      sem_rota = textos.count { |texto| texto.lines.none? { |linha| linha.start_with?('- nav_target:') } }
      expect(sem_rota).to be < 10, arquivo
    end
  end
end
