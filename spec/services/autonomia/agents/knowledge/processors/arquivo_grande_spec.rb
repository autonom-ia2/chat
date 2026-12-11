require 'rails_helper'

# #3540 — o arquivo maior que o teto é lido até ele, com a flag rag_corte_formatos, no material da base de um agente: a
# apresentação slide a slide na ordem, o Word pelos primeiros bytes do document.xml (o Nokogiri monta a árvore até o
# corte). O que ficou de fora vai ao aviso (Source#paginas_de_fora, com a unidade). Sem a flag, grande demais, como antes.
# Arquivos sintéticos, montados aqui: nada de arquivo de cliente.
RSpec.describe Autonomia::Agents::Knowledge::Processors do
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
    file = double('attachment', attached?: true, download: bytes) # rubocop:disable RSpec/VerifiedDoubles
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
      %(<?xml version="1.0"?><p:sld #{espacos}><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>#{texto}</a:t></a:r></a:p>) +
        '</p:txBody></p:sp></p:spTree></p:cSld></p:sld>'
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
    let(:corpo) { para('Tabela de preços') + tabela((1..60).map { |numero| ["Plano #{numero}", "R$ #{numero}0,00"] }) }
    let(:documento) { %(<?xml version="1.0"?><w:document #{w}><w:body>#{corpo}</w:body></w:document>) }
    let(:material) { fonte('docx', zipar('word/document.xml' => documento)) }

    def para(texto)
      "<w:p><w:r><w:t>#{texto}</w:t></w:r></w:p>"
    end

    def tabela(linhas)
      "<w:tbl>#{linhas.map { |celulas| "<w:tr>#{celulas.map { |celula| "<w:tc>#{para(celula)}</w:tc>" }.join}</w:tr>" }.join}</w:tbl>"
    end

    # O teto cai no meio da tabela, dentro de uma palavra.
    before { stub_const('Autonomia::Agents::Knowledge::Processors::Docx::MAX_DECOMPRESSED_BYTES', documento.index('R$ 300,00') + 4) }

    context 'with the flag on' do
      before { account.enable_features!('rag_corte_formatos') }

      # O parágrafo cortado (a célula "R$ 3…") fica de fora; a fileira dele sai com o que veio inteiro. Ilegível ou
      # pouco, o material segue o caminho de sempre do Revisor (Material::Motivo), sem estado novo.
      it 'reads the first part, without the paragraph cut in half, and marks it as a part' do
        texto = Autonomia::Agents::Knowledge::Processors::Docx.new(material).extract
        linhas = texto.split("\n")

        expect(linhas.first).to eq('Tabela de preços')
        expect(linhas.last(2)).to eq(['Plano 29 | R$ 290,00', 'Plano 30'])
        expect(texto).not_to include('<w:', 'R$ 300')
        expect(material.paginas_de_fora).to eq('unidade' => 'parte', 'ate' => 'Plano 30')
      end

      it 'gives the blocks of what was read, the table with what was read of it' do
        Autonomia::Agents::Knowledge::Processors::Docx.new(material).extract

        expect(material.blocos).to be_present
        expect(material.blocos.to_s).to include('Plano 29').and(exclude('Plano 31'))
      end

      # Abaixo do teto, quanto se lê em parte: o pico de memória não vai sempre ao do maior Word que cabe.
      it 'reads in part no more than the part limit, below the cap' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Docx::MAX_DECOMPRESSED_BYTES', documento.bytesize - 1)
        stub_const('Autonomia::Agents::Knowledge::Processors::Base::LIMITE_DA_LEITURA_EM_PARTE', documento.index('R$ 100,00') + 4)

        linhas = Autonomia::Agents::Knowledge::Processors::Docx.new(material).extract.split("\n")

        expect(linhas.last(2)).to eq(['Plano 9 | R$ 90,00', 'Plano 10'])
      end

      it 'leaves nothing out of a document that fits' do
        stub_const('Autonomia::Agents::Knowledge::Processors::Docx::MAX_DECOMPRESSED_BYTES', 50_000_000)

        expect(Autonomia::Agents::Knowledge::Processors::Docx.new(material).extract).to include('Plano 60 | R$ 600,00')
        expect(material.paginas_de_fora).to be_nil
      end
    end

    it 'is too large with the flag off, as before' do
      expect { Autonomia::Agents::Knowledge::Processors::Docx.new(material).extract }.to raise_error(extracao_falhou, 'docx_too_large')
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
      Zip::File.open_buffer(bytes) { |zip| zip.entries.select { |entry| entry.name.end_with?('.xml', '.rels') }.sum(&:size) }
    end

    # A foto dentro da planilha não é aberta pelo Roo: não conta no teto.
    it 'does not count the pictures inside the spreadsheet against the cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Xlsx::MAX_DECOMPRESSED_BYTES', tamanho_do_que_o_roo_le(com_foto) + 100)

      expect(Autonomia::Agents::Knowledge::Processors::Xlsx.new(fonte('xlsx', com_foto)).extract).to include('plano | preco')
    end

    it 'is still too large when what roo reads passes the cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Xlsx::MAX_DECOMPRESSED_BYTES', tamanho_do_que_o_roo_le(com_foto) - 1)

      expect { Autonomia::Agents::Knowledge::Processors::Xlsx.new(fonte('xlsx', com_foto)).extract }.to raise_error(extracao_falhou, 'xlsx_too_large')
    end
  end
end
