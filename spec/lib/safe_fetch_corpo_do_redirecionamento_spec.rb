require 'rails_helper'

# #3945 — o corpo de um redirecionamento que vai ser seguido não é lido, nem descompactado. Com servidor real e sem o
# WebMock, que entrega a resposta já lida e esconderia a falha. Os dois caminhos passam pelo mesmo exemplo.
RSpec.describe SafeFetch do
  let(:destino) do
    servidor_http_local { |s, cliente| s.escrever(cliente, "#{s.cabecalhos(200, 'text/plain', 7)}chegou!") }
  end

  after do
    origem.parar
    destino.parar
  end

  def responder_302(servidor, cliente, tamanho, *extras)
    cabecalhos = ['HTTP/1.1 302 Found', "Location: #{destino.url('/final')}", "Content-Length: #{tamanho}", 'Connection: close', *extras]
    servidor.escrever(cliente, "#{cabecalhos.join("\r\n")}\r\n\r\n")
  end

  def baixar
    lido = nil
    sem_webmock do
      described_class.fetch(origem.url('/inicio'), max_bytes: 100, validate_content_type: false) { |r| lido = r.tempfile.read }
    end
    lido
  end

  shared_examples 'a redirect whose body is never read' do
    context 'with a large compressed body' do
      let(:corpo) { Zlib.gzip('a' * 3.megabytes) }
      let(:origem) do
        servidor_http_local do |s, cliente|
          responder_302(s, cliente, corpo.bytesize, 'Content-Encoding: gzip')
          s.escrever(cliente, corpo)
        end
      end

      it 'follows the redirect without inflating the body' do
        allow(Zlib::Inflate).to receive(:new).and_call_original

        expect(baixar).to eq('chegou!')
        expect(Zlib::Inflate).not_to have_received(:new)
      end
    end

    context 'with a large plain body' do
      let(:total) { 32.megabytes }
      let(:origem) do
        servidor_http_local do |s, cliente|
          responder_302(s, cliente, total)
          loop { break if s.bytes_escritos >= total || !s.escrever(cliente, 'x' * 65_536) }
        end
      end

      it 'follows the redirect and closes the connection instead of reading the body' do
        expect(baixar).to eq('chegou!')
        origem.parar

        expect(origem.bytes_escritos).to be < total
      end
    end
  end

  context 'when going through ssrf_filter' do
    # O servidor do teste vive em 127.0.0.1, que o ssrf_filter recusa: só a checagem do endereço é liberada aqui.
    before { allow(SsrfFilter).to receive(:unsafe_ip_address?).and_return(false) }

    it_behaves_like 'a redirect whose body is never read'
  end

  context 'when the private network is allowed' do
    around { |example| with_modified_env('SAFE_FETCH_ALLOW_PRIVATE_NETWORK' => 'true') { example.run } }

    it_behaves_like 'a redirect whose body is never read'
  end
end
