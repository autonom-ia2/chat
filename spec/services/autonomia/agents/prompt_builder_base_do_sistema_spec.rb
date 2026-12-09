require 'rails_helper'

# #3570 — a base que o sistema semeia (contratado e Guia) chega inteira ao modelo; o material do cliente continua cortado
# em SNIPPET_MAX_CHARS.
RSpec.describe Autonomia::Agents::PromptBuilder do
  let(:longo) { "### Cláusula longa\n#{'a' * 2_000} resposta do fim" }

  def trecho(metadata)
    source = Autonomia::Agents::Source.new(source_type: 'md', metadata: metadata)
    Autonomia::Agents::KnowledgeEntry.new(content: longo, source: source)
  end

  it 'cuts the customer material at the prompt limit' do
    expect(described_class.conteudo_do_trecho(trecho({}))).to eq(longo[0, described_class::SNIPPET_MAX_CHARS])
  end

  it 'keeps the whole block of a hired agent base' do
    expect(described_class.conteudo_do_trecho(trecho(Autonomia::Agents::Contratados::Base::MARCA_DA_FONTE => true))).to eq(longo)
  end

  it 'keeps the whole flow of the Platform Guide' do
    expect(described_class.conteudo_do_trecho(trecho('guide_scope' => 'product'))).to eq(longo)
  end

  it 'cuts a piece without source' do
    entrada = Autonomia::Agents::KnowledgeEntry.new(content: longo)

    expect(described_class.conteudo_do_trecho(entrada).length).to eq(described_class::SNIPPET_MAX_CHARS)
  end
end
