require 'rails_helper'

# #3540 — o arquivo maior que o teto é lido até ele, com a flag rag_corte_formatos, no material da base de um agente: a
# apresentação slide a slide na ordem, o Word em fluxo, um parágrafo ou tabela por vez, até os 5 milhões de caracteres. O
# que ficou de fora vai ao aviso (Source#paginas_de_fora, com a unidade). Sem a flag, grande demais, como antes.
# Arquivos sintéticos, montados aqui: nada de arquivo de cliente.
RSpec.describe 'Processadores: o arquivo maior que o teto' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:fonte_struct) { Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, :paginas_de_fora, keyword_init: true) }
  let(:extracao_falhou) { Autonomia::Agents::Knowledge::Processors::Base::ExtractionError }

  def zipar(entradas)
    tmp = Tempfile.new(['fixture', '.zip'])
    tmp.close
    Zip::File.open(tmp.path, Zip::File::CREATE) do |zip|
      entradas.each { |nome, conteudo| zip.get_output_stream(nome) { |out| out.write(conteudo) } }
    end
    File.binread(tmp.path).tap { tmp.unlink }
  end

  def fonte(tipo, bytes)
    file = anexo_de_teste(bytes)
    fonte_struct.new(id: 1, reference: "material.#{tipo}", source_type: tipo, file: file, account: account, agent: agente)
  end

  describe 'Pptx' do
    let(:espacos) do
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' \
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"'
    end
    let(:slides) { (1..5).to_h { |numero| ["ppt/slides/slide#{numero}.xml", slide("Plano #{numero}")] } }
    let(:material) { fonte('pptx', zipar(slides)) }
    let(:tamanho_do_slide) { slide('Plano 1').bytesize }

    def slide(texto)
      inicio = %(<?xml version="1.0"?><p:sld #{espacos}><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>#{texto}</a:t></a:r></a:p>)
      "#{inicio}</p:txBody></p:sp></p:spTree></p:cSld></p:sld>"
    end

    before { stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', (tamanho_do_slide * 3) + 1) }

    context 'with the flag on' do
      before { account.enable_features!('rag_corte_formatos') }

      it 'reads the slides that fit, in order, and tells how many of how many' do
        texto = Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract

        expect(texto).to eq("Slide 1:\nPlano 1\n\nSlide 2:\nPlano 2\n\nSlide 3:\nPlano 3")
        expect(material.paginas_de_fora).to eq('unidade' => 'slides', 'texto_alem_do_teto' => 2, 'paginas_total' => 5)
      end

      it 'gives the blocks of the slides read only' do
        Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract

        expect(material.blocos.filter_map { |bloco| bloco[:texto] if bloco[:tipo] == :titulo }).to eq(['Slide 1', 'Slide 2', 'Slide 3'])
      end

      it 'leaves nothing out of a presentation that fits' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', 50_000_000)

        Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract

        expect(material.paginas_de_fora).to be_nil
      end

      # #3540 — cada slide vira árvore sozinho: o slide maior que o teto para a leitura ali.
      it 'stops before a slide above the slide limit' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', 50_000_000)
        grande = slides.merge('ppt/slides/slide3.xml' => slide("Plano 3 #{'x' * 500}"))
        stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DO_SLIDE', tamanho_do_slide + 100)
        apresentacao = fonte('pptx', zipar(grande))

        expect(Autonomia::Agents::Knowledge::Processors::Pptx.new(apresentacao).extract).to eq("Slide 1:\nPlano 1\n\nSlide 2:\nPlano 2")
        expect(apresentacao.paginas_de_fora).to eq('unidade' => 'slides', 'texto_alem_do_teto' => 3, 'paginas_total' => 5)
      end

      it 'stops at the slide that passes the text cap, counted without building the tree' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', 50_000_000)
        stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 'Plano 1'.length * 4)

        expect(Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract).to end_with("Slide 4:\nPlano 4")
        expect(material.paginas_de_fora).to include('texto_alem_do_teto' => 1)
      end

      it 'is still too large when not even the first slide fits' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Pptx::MAX_DECOMPRESSED_BYTES', 10)

        expect { Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract }.to raise_error(extracao_falhou, 'pptx_too_large')
      end
    end

    it 'is too large with the flag off, as before' do
      expect { Autonomia::Agents::Knowledge::Processors::Pptx.new(material).extract }.to raise_error(extracao_falhou, 'pptx_too_large')
      expect(material.paginas_de_fora).to be_nil
    end
  end

  describe 'Docx' do
    let(:w) { 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"' }
    let(:corpo) { (1..60).map { |numero| para("Item #{numero} do manual") }.join }
    let(:documento) { %(<?xml version="1.0"?><w:document #{w}><w:body>#{corpo}</w:body></w:document>) }
    let(:material) { fonte('docx', zipar('word/document.xml' => documento)) }
    let(:docx) { Autonomia::Agents::Knowledge::Processors::Docx }
    let(:leitura) { Autonomia::Agents::Knowledge::Processors::LeituraLimitada }

    def para(texto)
      "<w:p><w:r><w:t>#{texto}</w:t></w:r></w:p>"
    end

    def tabela(linhas)
      "<w:tbl>#{linhas.map { |celulas| "<w:tr>#{celulas.map { |celula| "<w:tc>#{para(celula)}</w:tc>" }.join}</w:tr>" }.join}</w:tbl>"
    end

    # O teto do texto cai no meio do item 31: a leitura para no parágrafo inteiro de antes.
    before do
      stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', (1..30).sum { |numero| "Item #{numero} do manual".length + 1 } + 5)
    end

    context 'with the flag on' do
      before { account.enable_features!('rag_corte_formatos') }

      it 'reads up to the text cap, whole paragraphs only, and marks it as a part' do
        linhas = docx.new(material).extract.split("\n")

        expect(linhas.first).to eq('Item 1 do manual')
        expect(linhas.last).to eq('Item 30 do manual')
        expect(material.paginas_de_fora).to eq('unidade' => 'parte', 'ate' => 'Item 30 do manual')
      end

      it 'gives the blocks of what was read' do
        docx.new(material).extract

        textos = material.blocos.pluck(:texto).join("\n")
        expect(textos).to include('Item 30 do manual')
        expect(textos).not_to include('Item 31 do manual')
      end

      it 'leaves nothing out of a document that fits' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 5_000_000)

        expect(docx.new(material).extract).to end_with('Item 60 do manual')
        expect(material.paginas_de_fora).to be_nil
      end

      # A tabela acima do teto da unidade não entra sozinha na memória. No Word pequeno, o documento inteiro é lido em árvore,
      # como antes, sem os blocos; no grande, a leitura para antes dela. O XML é lido aos pedaços, como o grande.
      context 'with a table above the unit limit' do
        let(:corpo) { para('Antes da tabela') + tabela((1..200).map { |numero| ["Plano #{numero}", "R$ #{numero}0,00"] }) + para('Depois') }

        before do
          stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 5_000_000)
          stub_const("#{leitura}::PEDACO", 256)
          stub_const("#{docx}::MAX_DA_UNIDADE", 2_000)
        end

        it 'reads the whole small document as before, without the blocks', :aggregate_failures do
          texto = docx.new(material).extract

          expect(texto).to include('Plano 200 | R$ 2000,00')
          expect(texto).to end_with('Depois')
          expect(material.paginas_de_fora).to be_nil
          expect(material.blocos).to be_nil
        end

        it 'stops before the table and tells where it stopped when the document is too big for the whole tree' do
          stub_const("#{docx}::MAX_EM_ARVORE", 1_000)

          expect(docx.new(material).extract).to eq('Antes da tabela')
          expect(material.paginas_de_fora).to eq('unidade' => 'parte', 'ate' => 'Antes da tabela')
        end
      end

      # Um byte de controle que o XML proíbe (outro programa grava, o Word não) derruba o leitor em fluxo; a árvore se
      # recupera dele, como antes.
      context 'with a control character inside the text' do
        let(:corpo) { para('Um') + para("Dois\vtres") + para('Quatro') }

        it 'reads the whole document', :aggregate_failures do
          stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 5_000_000)
          texto = docx.new(material).extract

          expect(texto).to start_with('Um')
          expect(texto).to end_with('Quatro')
          expect(material.paginas_de_fora).to be_nil
        end
      end

      it 'stops where the XML passes the whole-document cap (zip bomb)' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 5_000_000)
        stub_const("#{leitura}::PEDACO", 256)
        stub_const("#{docx}::MAX_XML", documento.index('Item 21 '))

        texto = docx.new(material).extract
        expect(texto).to include('Item 19 do manual')
        expect(texto).not_to include('Item 21 do manual')
        expect(material.paginas_de_fora).to include('unidade' => 'parte')
      end

      # O "Parei em" mostra a última linha lida: a fileira da tabela com vírgulas, e cortada numa palavra inteira.
      context 'when the last thing read is a table row' do
        let(:corpo) { tabela([['Plano Família Nacional com cobertura ampla', 'R$ 290,00 por mês com reajuste anual pela ANS']]) + para('x' * 600) }

        it 'shows it with commas, cut at a word' do
          docx.new(material).extract

          expect(material.paginas_de_fora['ate']).to eq('Plano Família Nacional com cobertura ampla, R$ 290,00 por mês com reajuste...')
        end
      end
    end

    it 'reads the small document with a table above the unit limit with the flag off, as before' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 5_000_000)
      stub_const("#{docx}::MAX_DA_UNIDADE", 2_000)
      stub_const("#{leitura}::PEDACO", 256)
      corpo = para('Antes da tabela') + tabela((1..200).map { |numero| ["Plano #{numero}", "R$ #{numero}0,00"] })
      material = fonte('docx', zipar('word/document.xml' => %(<?xml version="1.0"?><w:document #{w}><w:body>#{corpo}</w:body></w:document>)))

      expect(docx.new(material).extract).to end_with('Plano 200 | R$ 2000,00')
    end

    it 'is too large with the flag off, as before' do
      expect { docx.new(material).extract }.to raise_error(extracao_falhou, 'docx_too_large')
      expect(material.paginas_de_fora).to be_nil
    end
  end

  describe 'Xlsx' do
    let(:planilha) { Axlsx::Package.new.tap { |pacote| pacote.workbook.add_worksheet { |aba| aba.add_row(%w[plano preco]) } }.to_stream.read }

    let(:com_foto) do
      Zip::OutputStream.write_buffer do |saida|
        Zip::InputStream.open(StringIO.new(planilha)) do |entrada|
          while (entry = entrada.get_next_entry)
            saida.put_next_entry(entry.name)
            saida.write(entrada.read)
          end
        end
        saida.put_next_entry('xl/media/image1.png')
        saida.write('x' * 50_000)
      end.string
    end

    def tamanho_do_que_o_roo_le(bytes)
      Zip::File.open_buffer(StringIO.new(bytes)).entries.select { |entry| entry.name.end_with?('.xml', '.rels') }.sum(&:size)
    end

    # A foto dentro da planilha não é aberta pelo Roo: não conta no teto.
    it 'does not count the pictures inside the spreadsheet against the cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Xlsx::MAX_DECOMPRESSED_BYTES', tamanho_do_que_o_roo_le(com_foto) + 100)

      expect(Autonomia::Agents::Knowledge::Processors::Xlsx.new(fonte('xlsx', com_foto)).extract).to include('plano | preco')
    end

    # O Roo grava as fotos no disco: a "foto" que passa do teto do que ele grava é grande demais.
    it 'is too large when the pictures roo writes to disk pass their cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Xlsx::MAX_EXTRAIDO_BYTES', tamanho_do_que_o_roo_le(com_foto) + 49_999)

      expect { Autonomia::Agents::Knowledge::Processors::Xlsx.new(fonte('xlsx', com_foto)).extract }.to raise_error(extracao_falhou, 'xlsx_too_large')
    end

    it 'is still too large when what roo reads passes the cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Xlsx::MAX_DECOMPRESSED_BYTES', tamanho_do_que_o_roo_le(com_foto) - 1)

      expect { Autonomia::Agents::Knowledge::Processors::Xlsx.new(fonte('xlsx', com_foto)).extract }.to raise_error(extracao_falhou, 'xlsx_too_large')
    end
  end
end
