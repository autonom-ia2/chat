require 'rails_helper'

# #1431 (PR 2a, #3536) — o JSON da base é lido pelas chaves: cada chave de objeto vira uma seção (o nível é a
# profundidade, e o caminho fica "Documento › clinica › convenios"); os campos simples de um objeto viram um parágrafo
# com um item por campo; cada objeto de uma lista vira um item com todos os campos juntos (o nome e o preço no mesmo
# item). Só com a flag rag_corte_formatos; o texto devolvido é o de antes.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Json do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:dados) { {} }
  let(:file) { double('attachment', attached?: true, download: dados.to_json) } # rubocop:disable RSpec/VerifiedDoubles
  let(:fonte) do
    Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'clinica.json', source_type: 'json', file: file, account: account, agent: agente)
  end

  def blocos
    described_class.new(fonte).extract
    fonte.blocos
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    context 'with nested objects and a list of objects' do
      let(:dados) do
        { 'clinica' => { 'nome' => 'Clinica Vida', 'horario' => 'seg a sex, 8h-18h', 'especialidades' => %w[cardio orto],
                         'endereco' => { 'rua' => 'Rua A, 10', 'cidade' => 'Curitiba' } },
          'convenios' => [{ 'nome' => 'Previna', 'carencia_dias' => 30, 'ativo' => true },
                          { 'nome' => 'Saude+', 'carencia_dias' => 0, 'reembolso' => 120.5 }] }
      end

      it 'reads each key as a section, with the fields as items', :aggregate_failures do
        expect(blocos).to eq(
          [{ tipo: :titulo, nivel: 1, texto: 'clinica' },
           { tipo: :paragrafo, texto: "nome: Clinica Vida\nhorario: seg a sex, 8h-18h\nespecialidades: cardio, orto",
             itens: ['nome: Clinica Vida', 'horario: seg a sex, 8h-18h', 'especialidades: cardio, orto'] },
           { tipo: :titulo, nivel: 2, texto: 'endereco' },
           { tipo: :paragrafo, texto: "rua: Rua A, 10\ncidade: Curitiba", itens: ['rua: Rua A, 10', 'cidade: Curitiba'] },
           { tipo: :titulo, nivel: 1, texto: 'convenios' },
           { tipo: :paragrafo,
             texto: "nome: Previna | carencia_dias: 30 | ativo: true\nnome: Saude+ | carencia_dias: 0 | reembolso: 120.5",
             itens: ['nome: Previna | carencia_dias: 30 | ativo: true', 'nome: Saude+ | carencia_dias: 0 | reembolso: 120.5'] }]
        )
      end
    end

    context 'with an object inside an item of a list' do
      let(:dados) { { 'planos' => [{ 'nome' => 'Ouro', 'precos' => { 'mensal' => 90, 'anual' => 900 }, 'extras' => [{ 'item' => 'dental' }] }] } }

      it 'keeps the inner fields in the same item, with the key before them' do
        expect(blocos.last[:itens]).to eq(['nome: Ouro | precos › mensal: 90 | precos › anual: 900 | extras › item: dental'])
      end
    end

    context 'with a list of objects at the top' do
      let(:dados) { [{ 'pergunta' => 'Tem estacionamento?', 'resposta' => 'Sim, gratuito.' }] }

      it 'reads each object as an item under the document' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'pergunta: Tem estacionamento? | resposta: Sim, gratuito.',
                                itens: ['pergunta: Tem estacionamento? | resposta: Sim, gratuito.'] }])
      end
    end

    context 'with empty values' do
      let(:dados) { { 'clinica' => { 'nome' => 'Vida', 'site' => nil, 'fax' => '', 'filiais' => [] } } }

      it 'leaves the empty fields out' do
        expect(blocos.last[:itens]).to eq(['nome: Vida'])
      end
    end

    it 'returns the same text as before' do
      fonte.file = double('attachment', attached?: true, download: { 'loja' => 'Vida' }.to_json) # rubocop:disable RSpec/VerifiedDoubles
      expect(described_class.new(fonte).extract).to eq('loja Vida')
    end

    context 'with keys nested deeper than the title levels' do
      let(:dados) { (1..15).reverse_each.reduce({ 'fim' => 'sim' }) { |dentro, n| { "k#{n}" => dentro } } }

      it 'keeps every title at the deepest level or above' do
        expect(blocos.select { |bloco| bloco[:tipo] == :titulo }.pluck(:nivel).max).to eq(9)
      end
    end

    # #3536 — a chave que se repetiria antes de cada campo do item multiplicava o texto antes do orçamento do corte.
    context 'with a list item whose key is far longer than a column title' do
      let(:chave) { 'K' * 100_000 }
      let(:dados) { [{ chave => (1..2_000).to_h { |n| ["f#{n}", 'x'] } }] }

      it 'writes the key once in the item instead of before every field', :aggregate_failures do
        item = blocos.sole[:itens].sole
        expect(item).to start_with("#{chave} | f1: x | f2: x")
        expect(item.length).to be < chave.length + 20_000
      end
    end

    context 'with fields that multiply the text beyond the budget' do
      let(:dados) { [{ 'K' * 110 => (1..30_000).to_h { |n| ["f#{n}", 'x'] } }] }

      before { allow(Rails.logger).to receive(:warn) }

      it 'gives no blocks and logs the sizes', :aggregate_failures do
        expect(blocos).to be_nil
        expect(Rails.logger).to have_received(:warn).with(a_string_including('blocos_acima_do_orcamento'))
      end
    end

    context 'with a key longer than the limit' do
      let(:chave) { 'a' * 301 }
      let(:dados) { { chave => { 'preco' => 90 } } }

      it 'reads the key as a paragraph' do
        expect(blocos).to eq([{ tipo: :paragrafo, texto: chave }, { tipo: :paragrafo, texto: 'preco: 90', itens: ['preco: 90'] }])
      end
    end

    context 'with a rich file' do
      let(:dados) do
        { 'clinica' => { 'nome' => 'Vida', 'telefones' => %w[0800 3333], 'endereco' => { 'rua' => 'A', 'numero' => 1 } },
          'planos' => [{ 'nome' => 'Ouro', 'precos' => { 'mensal' => 90 } }, { 'nome' => 'Prata', 'vazio' => nil }],
          'avisos' => ['Sem carencia', %w[Pix Boleto]] }
      end

      it 'returns the same text as with the flag off' do
        ligado = described_class.new(fonte).extract
        account.disable_features!('rag_corte_formatos')
        expect(described_class.new(fonte).extract).to eq(ligado)
      end
    end
  end

  context 'with the flag off' do
    let(:dados) { { 'clinica' => { 'nome' => 'Vida' } } }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with only the PDF flag on (rag_corte_por_estrutura)' do
    let(:dados) { { 'clinica' => { 'nome' => 'Vida' } } }

    before { account.enable_features!('rag_corte_por_estrutura') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but the platform guide (system_key)' do
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: { 'system_key' => 'guia' }) }
    let(:dados) { { 'clinica' => { 'nome' => 'Vida' } } }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end

  context 'with the flag on but no agent (a file sent in the chat)' do
    let(:agente) { nil }
    let(:dados) { { 'clinica' => { 'nome' => 'Vida' } } }

    before { account.enable_features!('rag_corte_formatos') }

    it 'leaves the blocks out' do
      expect(blocos).to be_nil
    end
  end
end
