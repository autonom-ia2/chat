require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Ingestor do
  let(:account) { create(:account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support')
  end
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'pdf', status: :pending)
  end
  let(:processor) { instance_double(Autonomia::Agents::Knowledge::Processors::Pdf) }
  let(:embedder) { instance_double(Autonomia::Agents::EmbeddingService) }
  let(:classifier) { instance_double(Autonomia::Agents::Knowledge::DocumentClassifier) }

  # Documento de prosa com um cabeçalho gritado + corpo — gera >= 1 chunk com heading herdado.
  let(:text) do
    "POLITICA DE REEMBOLSO\n\nO reembolso integral e processado em ate trinta dias uteis para o cliente."
  end
  let(:doc_classification) do
    { topics: ['Reembolso'], entities: ['Plano Plus'], doc_style: 'formal' }
  end
  # Vetor fake com a dimensão da coluna ativa (1536) — extraído p/ constante local (Performance).
  let(:fake_vector) { Array.new(1536, 0.1) }

  def run!
    token = source.begin_ingestion!
    described_class.new(source: source, token: token).perform
  end

  before do
    # O Ingestor chama Processors::Dispatcher.for (método de classe verificável); stubamos o
    # dispatcher p/ não tocar o extrator real de PDF.
    allow(Autonomia::Agents::Knowledge::Processors::Dispatcher).to receive(:for).with(source).and_return(processor)
    allow(processor).to receive_messages(extract: text, tipo_lido: 'pdf')
    # 1 vetor por chunk (qualquer chunk count); vetor não-vazio p/ passar do guard de embeddings.
    allow(embedder).to receive(:embed_batch) { |chunks| chunks.map { fake_vector } }
    allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(embedder)
    allow(Autonomia::Agents::Knowledge::DocumentClassifier).to receive(:new).and_return(classifier)
    allow(classifier).to receive(:classify).and_return(doc_classification)
  end

  describe '#perform' do
    it 'calls the DocumentClassifier exactly once for the source' do
      # Assert
      expect(Autonomia::Agents::Knowledge::DocumentClassifier).to receive(:new)
        .with(source: source, text: text).once.and_return(classifier)
      expect(classifier).to receive(:classify).once.and_return(doc_classification)

      # Act
      run!
    end

    it 'stamps deterministic per-chunk metadata (source_type + heading + material_type + keywords)' do
      # Act
      run!

      # Assert
      meta = source.reload.knowledge_entries.order(:chunk_index).first.metadata
      expect(meta).to include(
        'source_type' => 'pdf', 'section_heading' => 'POLITICA DE REEMBOLSO', 'material_type' => 'prose'
      )
      expect(meta['keywords']).to include('reembolso')
    end

    it 'stamps the document classification (doc.topics/entities/style) on the chunk metadata' do
      # Act
      run!

      # Assert
      doc = source.reload.knowledge_entries.order(:chunk_index).first.metadata['doc']
      expect(doc).to eq('topics' => ['Reembolso'], 'entities' => ['Plano Plus'], 'style' => 'formal')
    end

    it 'embeds the chunk TEXT (heading-inherited), one vector per chunk' do
      # Assert — o embedder recebe strings, não hashes; e o texto carrega o cabeçalho herdado.
      expect(embedder).to receive(:embed_batch) do |chunks|
        expect(chunks).to all(be_a(String))
        expect(chunks.first).to start_with('POLITICA DE REEMBOLSO')
        chunks.map { fake_vector }
      end

      # Act
      run!
    end

    it 'raises EmptyExtraction and writes nothing when extraction is empty' do
      # Arrange
      allow(processor).to receive(:extract).and_return('   ')

      # Act / Assert
      expect { run! }.to raise_error(described_class::EmptyExtraction)
      expect(source.reload.knowledge_entries.count).to eq(0)
    end

    it 'still ingests when the classifier degrades to empty (best-effort)' do
      # Arrange — classificação vazia (IA indisponível): metadata.doc fica com listas vazias, mas os
      # entries são gravados normalmente (a classificação nunca bloqueia a ingestão).
      allow(classifier).to receive(:classify).and_return(topics: [], entities: [], doc_style: nil)

      # Act
      count = run!

      # Assert
      expect(count).to be >= 1
      meta = source.reload.knowledge_entries.first.metadata
      expect(meta.dig('doc', 'topics')).to eq([])
      expect(meta.dig('doc', 'style')).to be_nil
    end
  end

  # #1426 (t4e) — PDF grande dividido em seções pelo processador: cada trecho guarda as páginas da seção de onde veio.
  describe '#perform with the sections of a large PDF' do
    let(:secoes) do
      [{ 'paginas' => [1, 25], 'texto' => "COBERTURAS\n\nA cobertura basica protege o veiculo contra colisao e incendio." },
       { 'paginas' => [201, 225], 'texto' => "ASSISTENCIA 24 HORAS\n\nO guincho atende ate duzentos quilometros da residencia." }]
    end

    before do
      allow(processor).to receive(:extract) do
        source.secoes = secoes
        secoes.pluck('texto').join("\n\n")
      end
    end

    it 'stamps the pages of its section on every chunk' do
      run!

      entries = source.reload.knowledge_entries.order(:chunk_index)
      guincho = entries.find { |entry| entry.content.include?('guincho') }
      expect(guincho.metadata['paginas']).to eq([201, 225])
      expect(entries.first.metadata['paginas']).to eq([1, 25])
    end

    it 'keeps the chunk index continuous across the sections' do
      run!

      expect(source.reload.knowledge_entries.order(:chunk_index).pluck(:chunk_index)).to eq((0...source.knowledge_entries.count).to_a)
    end
  end

  # #1431 (F1) — o processor entregou blocos (flag rag_corte_por_estrutura): o corte é por seção, e não pelo Chunker.
  describe '#perform with the blocks the processor read' do
    let(:blocos) do
      [{ tipo: :titulo, nivel: 1, texto: 'COBERTURAS', pagina: 3 },
       { tipo: :paragrafo, texto: 'A cobertura basica protege o veiculo contra colisao, incendio e roubo total. ' * 4, pagina: 3 },
       { tipo: :titulo, nivel: 1, texto: 'ASSISTENCIA 24 HORAS', pagina: 9 },
       { tipo: :paragrafo, texto: 'O guincho atende ate duzentos quilometros da residencia do segurado. ' * 4, pagina: 9 }]
    end

    before do
      allow(processor).to receive(:extract) do
        source.blocos = blocos
        blocos.pluck(:texto).join("\n\n")
      end
    end

    it 'cuts by section, with the path and the pages on every piece', :aggregate_failures do
      source.update!(reference: 'condicoes-gerais.pdf')
      run!

      guincho = source.reload.knowledge_entries.order(:chunk_index).last
      expect(guincho.content).to start_with("condicoes-gerais › ASSISTENCIA 24 HORAS\n\n")
      expect(guincho.metadata).to include('paginas_do_trecho' => [9, 9], 'section_heading' => 'ASSISTENCIA 24 HORAS',
                                          'material_type' => 'secao')
      expect(guincho.metadata['caminho']).to eq(['condicoes-gerais', 'ASSISTENCIA 24 HORAS'])
      expect(guincho.metadata['secao_id']).to be_present
    end

    # PR 2b (#3536): as linhas da planilha que o trecho cobre vão ao metadado, como as páginas.
    context 'with the lines of a spreadsheet' do
      let(:blocos) do
        [{ tipo: :titulo, nivel: 1, texto: 'Planos' },
         { tipo: :tabela, texto: 'Plano: Ouro | Valor: 90', itens: ['Plano: Ouro | Valor: 90'], sozinho: true, linhas: [2, 2] }]
      end

      it 'keeps them on the piece' do
        run!

        expect(source.reload.knowledge_entries.sole.metadata).to include('linhas' => [2, 2], 'material_type' => 'secao')
      end
    end

    # PR 1b: o trecho de item aponta para o chunk_index do trecho da seção; o vetor vazio no meio não pode deslocá-lo, e o
    # "N trechos" do material não conta item.
    context 'with item pieces' do
      let(:fileiras) { (1..4).map { |n| "Prazo: #{n * 15} dias | % do premio: #{n * 10}%" } }
      let(:blocos) do
        [{ tipo: :titulo, nivel: 1, texto: 'COBERTURAS', pagina: 3 },
         { tipo: :paragrafo, texto: 'A cobertura basica protege o veiculo contra colisao, incendio e roubo total. ' * 4, pagina: 3 },
         { tipo: :titulo, nivel: 1, texto: 'PRAZO CURTO', pagina: 9 },
         { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras, pagina: 9 }]
      end

      it 'keeps the pointer of every item on its section piece, even after an empty vector', :aggregate_failures do
        allow(embedder).to receive(:embed_batch) { |chunks| chunks.each_with_index.map { |_, indice| indice.zero? ? [] : fake_vector } }

        count = run!
        entries = source.reload.knowledge_entries.order(:chunk_index).to_a
        itens = entries.select { |entry| entry.metadata['material_type'] == 'item' }

        expect(itens.size).to eq(4)
        pai = ->(item) { entries.find { |e| e.chunk_index == item.metadata['trecho_da_secao'] } }
        expect(itens).to all(satisfy { |item| pai.call(item)&.content&.include?(item.content.split("\n\n", 2).last) })
        expect(count).to eq(1)
      end
    end

    # A chave `paginas` é a seção de 25 páginas do material grande: o ResumoPorSecao agrupa por ela (chamada paga por
    # seção) e o Revisor reconhece o material grande por ela. PDF pequeno não a recebe só por ter sido cortado por seção.
    it 'gives a small PDF no `paginas`, so the summary by section and the Reviewer see a small material' do
      run!

      expect(source.reload.knowledge_entries.where("metadata ? 'paginas'")).to be_empty
    end

    it 'stamps the 25-page section where each piece starts on a large PDF', :aggregate_failures do
      allow(processor).to receive(:extract) do
        source.blocos = blocos
        source.secoes = [{ 'paginas' => [1, 5], 'texto' => 'COBERTURAS' }, { 'paginas' => [6, 10], 'texto' => 'ASSISTENCIA' }]
        blocos.pluck(:texto).join("\n\n")
      end
      run!

      entries = source.reload.knowledge_entries.order(:chunk_index)
      expect(entries.first.metadata).to include('paginas' => [1, 5], 'paginas_do_trecho' => [3, 3])
      expect(entries.last.metadata).to include('paginas' => [6, 10], 'paginas_do_trecho' => [9, 9])
    end

    context 'with blocks without a page (DOCX, MD, JSON)' do
      let(:blocos) do
        [{ tipo: :titulo, nivel: 1, texto: 'COBERTURAS' },
         { tipo: :paragrafo, texto: 'A cobertura basica protege o veiculo contra colisao, incendio e roubo total. ' * 4 }]
      end

      it 'leaves the pages out of the metadata', :aggregate_failures do
        run!

        entry = source.reload.knowledge_entries.first
        expect(entry.metadata).not_to have_key('paginas_do_trecho')
        expect(entry.metadata).not_to have_key('paginas')
      end
    end

    # #3618 — a página de um site começa o caminho pelo domínio, e não pelo "nome do arquivo" do endereço.
    context 'with the page of a site' do
      before do
        source.update!(source_type: 'link', reference: 'https://www.clinicavida.com.br/', external_link: 'https://www.clinicavida.com.br/')
        allow(processor).to receive(:tipo_lido).and_return('link')
      end

      it 'starts the path with the domain', :aggregate_failures do
        run!

        entry = source.reload.knowledge_entries.order(:chunk_index).first
        expect(entry.content).to start_with("www.clinicavida.com.br › COBERTURAS\n\n")
        expect(entry.metadata['caminho']).to eq(['www.clinicavida.com.br', 'COBERTURAS'])
      end

      it 'keeps the name of the file when the link led to one' do
        source.update!(reference: 'https://www.clinicavida.com.br/condicoes-gerais.pdf')
        allow(processor).to receive(:tipo_lido).and_return('pdf')
        run!

        expect(source.reload.knowledge_entries.order(:chunk_index).first.content).to start_with("condicoes-gerais › COBERTURAS\n\n")
      end
    end

    # O caminho se repete em cada trecho, o título da coluna em cada fileira, e a fileira de novo como trecho de item: o
    # arquivo de fora não multiplica o texto além do orçamento. O piso é zerado para medir com material pequeno.
    context 'with a budget for the cut by section' do
      let(:colunas) { ['Mensalidade acomodacao apartamento (R$)', 'Mensalidade acomodacao enfermaria (R$)', 'Coparticipacao consulta (R$)'] }
      let(:fileiras) { (1..30).map { |n| colunas.map { |coluna| "#{coluna}: #{n}0,00" }.join(' | ') } }
      let(:blocos) { [{ tipo: :titulo, nivel: 1, texto: 'TABELA DE PRECOS' }, { tipo: :tabela, texto: fileiras.join("\n"), itens: fileiras }] }
      let(:texto_lido) { (1..30).map { |n| (["#{n}0,00"] * 3).join(' | ') }.join("\n") }

      before do
        stub_const('Autonomia::Agents::Knowledge::CortePorSecao::PISO_DO_ORCAMENTO', 0)
        allow(processor).to receive(:extract) do
          source.blocos = blocos
          texto_lido
        end
        allow(Rails.logger).to receive(:warn)
      end

      it 'keeps a price table with descriptive column titles in the cut by section' do
        run!

        expect(source.reload.knowledge_entries.pluck(:metadata)).to all(include('caminho'))
      end

      context 'with pieces beyond the budget' do
        let(:texto_lido) { 'Tabela de precos dos planos de saude.' }

        it 'cuts the text read with the Chunker and logs the sizes', :aggregate_failures do
          run!

          expect(source.reload.knowledge_entries.pluck(:metadata)).to all(satisfy { |metadata| metadata['caminho'].nil? })
          expect(Rails.logger).to have_received(:warn).with(a_string_including('corte_por_secao_acima_do_orcamento'))
        end
      end
    end

    it 'leaves the document name out of the path when the material has none' do
      source.update!(reference: nil)
      run!

      expect(source.reload.knowledge_entries.order(:chunk_index).last.content).to start_with("ASSISTENCIA 24 HORAS\n\n")
    end
  end

  it 'leaves the pages out of the metadata when the material has no sections' do
    run!

    expect(source.reload.knowledge_entries.first.metadata).not_to have_key('paginas')
  end

  # B1 — com o modelo 3-large ativo, o Ingestor grava na coluna halfvec `embedding_large` (SQL cru) e
  # deixa a coluna legada `embedding` (vector 1536) NULL — a base fica pronta p/ o cutover sem misturar.
  # #3541 — o link que levou a um arquivo: cortado como o arquivo, e o vazio diz qual arquivo era.
  describe '#perform with a link that led to a file' do
    let(:source) do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', status: :pending,
                                        external_link: 'https://93.184.216.34/tabela')
    end

    before { allow(processor).to receive(:tipo_lido).and_return('xlsx') }

    it 'cuts the text with the profile of the file it read' do
      allow(Autonomia::Agents::Knowledge::Chunker).to receive(:new).and_call_original

      run!

      expect(Autonomia::Agents::Knowledge::Chunker).to have_received(:new).with(text, source_type: 'xlsx')
    end

    it 'names the file in the empty extraction, with the same prefix' do
      allow(processor).to receive_messages(extract: '   ', tipo_lido: 'pdf')

      expect { run! }.to raise_error(described_class::EmptyExtraction, 'empty_extraction: pdf')
    end
  end

  # #3541 — reler um link de PDF: cada leitura baixa de novo, lê como PDF e a fonte continua sendo um link.
  describe '#perform reading a link to a PDF again' do
    let(:pdf) { Prawn::Document.new { text 'Tabela de precos: Plano Basico R$ 50 por mes' }.render }
    let(:source) do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', status: :pending,
                                        external_link: 'https://93.184.216.34/tabela.pdf')
    end

    before do
      allow(Autonomia::Agents::Knowledge::Processors::Dispatcher).to receive(:for).and_call_original
      allow(Autonomia::Agents::Knowledge::DocumentClassifier).to receive(:new).and_return(classifier)
      allow(Autonomia::Agents::Knowledge::Chunker).to receive(:new).and_call_original
      resultado = SafeFetch::Result.new(tempfile: StringIO.new(pdf.b), filename: 'tabela.pdf', content_type: 'application/pdf')
      allow(SafeFetch).to receive(:fetch).and_yield(resultado)
    end

    def ler_como_um_job_novo
      fonte = Autonomia::Agents::Source.find(source.id)
      token = fonte.begin_ingestion!
      count = described_class.new(source: fonte, token: token).perform
      fonte.mark_ready!(token, chunk_count: count)
      fonte
    end

    it 'reads the PDF every time and the material stays a link', :aggregate_failures do
      2.times { ler_como_um_job_novo }

      relida = Autonomia::Agents::Source.find(source.id)
      expect(relida.source_type).to eq('link')
      expect(relida.knowledge_entries.pluck(:content).join).to include('Plano Basico')
      expect(SafeFetch).to have_received(:fetch).twice
      expect(Autonomia::Agents::Knowledge::Chunker).to have_received(:new).with(anything, source_type: 'pdf').twice
    end
  end

  describe '#perform with the large embedding model active' do
    before do
      allow(Autonomia::Agents::Config).to receive(:active_embedding_model).and_return('text-embedding-3-large')
      allow(embedder).to receive(:embed_batch) { |chunks| chunks.map { Array.new(3072, 0.01) } }
    end

    it 'writes to embedding_large (halfvec) and leaves the legacy embedding NULL' do
      # Act
      run!

      # Assert
      entry = source.reload.knowledge_entries.order(:chunk_index).first
      expect(entry.read_attribute(:embedding)).to be_nil
      populated = Autonomia::Agents::KnowledgeEntry.where(id: entry.id).where.not(embedding_large: nil).count
      expect(populated).to eq(1)
    end
  end
end
