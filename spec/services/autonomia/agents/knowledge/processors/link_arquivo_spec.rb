require 'rails_helper'

# #3541 — o link que leva a um PDF, Word ou planilha é baixado e lido como se a pessoa tivesse mandado o arquivo. O tipo sai
# dos bytes, nunca do nome nem só do Content-Type.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Link do
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }
  # IP público literal: o UrlGuard não resolve DNS.
  let(:url) { 'https://93.184.216.34/tabela-de-precos' }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', external_link: url, status: :pending)
  end
  let(:processor) { described_class.new(source) }
  let(:pdf) { Prawn::Document.new { text 'Tabela de precos: Plano Basico R$ 50 por mes' }.render }

  def servido(bytes, content_type)
    result = SafeFetch::Result.new(tempfile: StringIO.new(bytes.b), filename: 'arquivo', content_type: content_type)
    allow(SafeFetch).to receive(:fetch).and_yield(result)
  end

  def zipado(entradas)
    Zip::OutputStream.write_buffer do |zip|
      entradas.each do |nome, conteudo|
        zip.put_next_entry(nome)
        zip.write(conteudo)
      end
    end.string
  end

  def docx(texto, estilo: nil)
    paragrafo = estilo ? "<w:pPr><w:pStyle w:val=\"#{estilo}\"/></w:pPr>" : ''
    zipado(
      '[Content_Types].xml' => '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      '_rels/.rels' => '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>',
      'word/document.xml' => '<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/' \
                             "wordprocessingml/2006/main\"><w:body><w:p>#{paragrafo}<w:r><w:t>#{texto}</w:t></w:r></w:p></w:body></w:document>"
    )
  end

  def xlsx
    Axlsx::Package.new.tap do |pacote|
      pacote.workbook.add_worksheet(name: 'Precos') do |planilha|
        planilha.add_row(%w[Plano Preco])
        planilha.add_row(['Basico', 50])
      end
    end.to_stream.read
  end

  def ler
    processor.extract
  end

  describe 'a link that leads to a file' do
    it 'reads a PDF as the PDF, and the material stays a link', :aggregate_failures do
      servido(pdf, 'application/pdf')

      expect(ler).to include('Plano Basico R$ 50')
      expect(processor.tipo_lido).to eq('pdf')
      expect(source.reload.source_type).to eq('link')
    end

    it 'reads a PDF the server sends as a generic binary or as a forced download', :aggregate_failures do
      servido(pdf, 'application/octet-stream')
      expect(described_class.new(source).extract).to include('Plano Basico')

      servido(pdf, 'application/force-download')
      expect(described_class.new(source).extract).to include('Plano Basico')
    end

    it 'trusts the bytes over a server that calls a PDF a page' do
      servido(pdf, 'text/html')

      expect(ler).to include('Plano Basico')
      expect(processor.tipo_lido).to eq('pdf')
    end

    # #3536 no ar com rag_corte_formatos: o Word do link entrega os blocos à própria fonte, e o Ingestor corta por seção.
    it 'hands the blocks of a Word document to the material when the account cuts by structure' do
      account.enable_features!('rag_corte_formatos')
      servido(docx('Coberturas', estilo: 'Heading1'), 'application/octet-stream')

      ler

      expect(source.blocos).to include(hash_including(tipo: :titulo, texto: 'Coberturas'))
    end

    it 'reads a Word document, also when the server sends it as a zip' do
      servido(docx('Plano Basico custa R$ 50'), 'application/zip')

      expect(ler).to include('Plano Basico custa R$ 50')
      expect(processor.tipo_lido).to eq('docx')
    end

    it 'reads a spreadsheet' do
      servido(xlsx, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')

      expect(ler).to include('Basico')
      expect(processor.tipo_lido).to eq('xlsx')
    end

    it 'says a broken PDF did not open, as for a sent file' do
      servido("%PDF-1.4\nnada aqui", 'application/pdf')

      expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, /\Apdf_parse_failed/)
    end

    it 'refuses a plain zip or an unknown binary as before, without reading it as a page', :aggregate_failures do
      servido(zipado('fotos/a.txt' => 'oi'), 'application/zip')
      expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'unsupported_type: application/zip')

      servido("\x00\x01\x02 qualquer coisa", 'application/octet-stream')
      expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, /\Aunsupported_type/)
      expect(processor.tipo_lido).to eq('link')
    end

    it 'still reads a page as a page' do
      servido('<html><body><p>Plano Basico R$ 50</p></body></html>', 'text/html')

      expect(ler).to eq('Plano Basico R$ 50')
      expect(processor.tipo_lido).to eq('link')
    end

    it 'asks the download for the file cap, the page cap by announced type, a total deadline and no video or image' do
      servido(pdf, 'application/pdf')

      ler

      expect(SafeFetch).to have_received(:fetch) do |_url, **opcoes|
        expect(opcoes[:max_bytes]).to eq(Autonomia::Agents::Source::MAX_FILE_BYTES)
        expect(opcoes[:max_bytes_by_content_type]).to include('text/' => described_class::MAX_BYTES)
        expect(opcoes[:total_timeout]).to eq(described_class::TOTAL_TIMEOUT)
        expect(opcoes[:allowed_content_types]).to include('application/pdf', 'application/zip', 'application/octet-stream',
                                                          'application/force-download', 'application/x-download')
        expect(opcoes[:allowed_content_types].none? { |tipo| tipo.start_with?('video/', 'image/') }).to be(true)
        expect(opcoes[:allowed_content_type_prefixes]).to eq(%w[text/ application/xhtml])
      end
    end
  end

  # O QUE O WEBMOCK NÃO EMULA: o corpo que chega aos pedaços, sem Content-Length. O teto vale DURANTE o download: o cliente
  # para de ler ao passar dele, sem baixar tudo para medir depois.
  describe 'the size cap, during the download' do
    let(:total) { 8.megabytes }
    let(:servidor) do
      tipo = content_type
      servidor_http_local do |s, cliente|
        s.escrever(cliente, "HTTP/1.1 200 OK\r\nContent-Type: #{tipo}\r\nConnection: close\r\n\r\n")
        loop { break if s.bytes_escritos >= total || !s.escrever(cliente, 'x' * 65_536) }
      end
    end
    let(:source) do
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', external_link: servidor.url('/arquivo'),
                                        status: :pending)
    end

    before do
      guarda = instance_double(Autonomia::Agents::Knowledge::UrlGuard, validate!: true)
      allow(Autonomia::Agents::Knowledge::UrlGuard).to receive(:new).and_return(guarda)
    end

    after { servidor.parar }

    def na_rede_local(&)
      with_modified_env('SAFE_FETCH_ALLOW_PRIVATE_NETWORK' => 'true') { sem_webmock(&) }
    end

    context 'with a file without Content-Length above the file cap' do
      let(:content_type) { 'application/pdf' }

      it 'stops reading at the cap and says too large' do
        stub_const("#{described_class}::MAX_BYTES_DO_ARQUIVO", 256.kilobytes)

        na_rede_local do
          expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'too_large')
        end
        servidor.parar

        expect(servidor.bytes_escritos).to be < total
      end
    end

    context 'with a page without Content-Length above the page cap, under the file cap' do
      let(:content_type) { 'text/html' }

      it 'keeps the page cap during the download' do
        stub_const("#{described_class}::MAX_BYTES", 128.kilobytes)

        na_rede_local do
          expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'too_large')
        end
        servidor.parar

        expect(servidor.bytes_escritos).to be < total
      end
    end
  end
end
