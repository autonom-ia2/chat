require 'rails_helper'

# #1431 (PR 2a, #3536) — o Markdown da base é lido pela árvore do próprio Markdown (commonmarker): o título com o nível,
# a lista com um item por entrada, a tabela com o cabeçalho de cada coluna, e o texto intacto (o `_` de
# `primeira_consulta` e do e-mail fica). Só com a flag rag_corte_por_estrutura; o texto devolvido é o de antes.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Markdown do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:markdown) { '' }
  let(:file) { double('attachment', attached?: true, download: markdown.dup.force_encoding('ASCII-8BIT')) } # rubocop:disable RSpec/VerifiedDoubles
  let(:fonte) do
    Struct.new(:reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'clinica.md', source_type: 'md', file: file, account: account, agent: agente)
  end

  def blocos
    described_class.new(fonte).extract
    fonte.blocos
  end

  it 'is the processor of the md material' do
    expect(Autonomia::Agents::Knowledge::Processors::Dispatcher.for(fonte)).to be_a(described_class)
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_por_estrutura') }

    context 'with titles, paragraphs and words with underscore' do
      let(:markdown) do
        "# Clinica Vida\n\nAtendemos de segunda a sexta.\n\n## Contato\n\nEscreva para joao_silva@vida.com.br " \
          "e informe a primeira_consulta.\nResposta em ate 2 dias.\n"
      end

      it 'reads each title with its level and keeps the text as written' do
        expect(blocos).to eq([{ tipo: :titulo, nivel: 1, texto: 'Clinica Vida' },
                              { tipo: :paragrafo, texto: 'Atendemos de segunda a sexta.' },
                              { tipo: :titulo, nivel: 2, texto: 'Contato' },
                              { tipo: :paragrafo,
                                texto: 'Escreva para joao_silva@vida.com.br e informe a primeira_consulta. Resposta em ate 2 dias.' }])
      end
    end

    context 'with emphasis, code and a link' do
      let(:markdown) { "O plano **Ouro** custa `R$ 90`. Agende [aqui](https://vida.com.br/agenda).\n" }

      it 'keeps the words, drops the marks and keeps the address of the link' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'O plano Ouro custa R$ 90. Agende aqui (https://vida.com.br/agenda).' }])
      end
    end

    context 'with a list after its opening line' do
      let(:markdown) { "Leve estes documentos:\n\n- RG ou CNH\n- Comprovante de residencia\n  com foto\n" }

      it 'keeps the list as one paragraph with one item per entry, opened by the line before it' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: "Leve estes documentos:\nRG ou CNH\nComprovante de residencia com foto",
                                itens: ['Leve estes documentos:', 'RG ou CNH', 'Comprovante de residencia com foto'] }])
      end
    end

    context 'with a nested list' do
      let(:markdown) { "1. Planos\n   - Bronze\n   - Prata\n2. Carencia\n" }

      it 'gives every entry its own item, in order' do
        expect(blocos.first[:itens]).to eq(%w[Planos Bronze Prata Carencia])
      end
    end

    context 'with a table' do
      let(:markdown) { "| Plano | Preco |\n|---|---|\n| Ouro | R$ 90 |\n| Prata | |\n" }

      it 'puts the header of each column on every row, and leaves the empty cell out' do
        expect(blocos).to eq([{ tipo: :tabela, texto: "Plano: Ouro | Preco: R$ 90\nPlano: Prata",
                                itens: ['Plano: Ouro | Preco: R$ 90', 'Plano: Prata'] }])
      end
    end

    context 'with a quote and a code block' do
      let(:markdown) { "> Atendimento 24 horas.\n\n```\nCODIGO_PROMO = VIDA10\n```\n" }

      it 'reads them as paragraphs' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Atendimento 24 horas.' },
                              { tipo: :paragrafo, texto: 'CODIGO_PROMO = VIDA10' }])
      end
    end

    it 'returns the same text as before' do
      fonte.file = double('attachment', attached?: true, download: "## Contato\n\nFale com **a gente**.") # rubocop:disable RSpec/VerifiedDoubles
      expect(described_class.new(fonte).extract).to eq("Contato\n\nFale com a gente.")
    end

    context 'with an HTML block' do
      let(:markdown) { "<table><tr><td>Plano</td><td>Preco</td></tr></table>\n" }

      it 'keeps the words of each element apart' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'Plano Preco' }])
      end
    end

    context 'with a rich file' do
      let(:markdown) do
        "# Clinica\n\nTexto com **negrito**, `codigo` e [link](https://x.com).\n\nLeve:\n\n- RG\n- CPF\n  - copia\n\n" \
          "| Plano | Preco |\n|---|---|\n| Ouro | R$ 90 |\n\n> Citacao\n\n<div><p>Plano</p></div>\n"
      end

      it 'returns the same text as with the flag off' do
        ligado = described_class.new(fonte).extract
        account.disable_features!('rag_corte_por_estrutura')
        expect(described_class.new(fonte).extract).to eq(ligado)
      end
    end
  end

  context 'with the flag off' do
    let(:markdown) { "# Clinica\n\nTexto." }

    it 'leaves the blocks out and returns the text as before', :aggregate_failures do
      expect(described_class.new(fonte).extract).to eq("Clinica\n\nTexto.")
      expect(fonte.blocos).to be_nil
    end
  end

  context 'with the flag on but the platform guide (system_key)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: { 'system_key' => 'guia' }) }
    let(:markdown) { "# Clinica\n\nTexto." }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but no agent (a file sent in the chat)' do
    let(:agente) { nil }
    let(:markdown) { "# Clinica\n\nTexto." }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end
end
