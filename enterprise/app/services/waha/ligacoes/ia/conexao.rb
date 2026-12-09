require 'async'
require 'async/http/endpoint'
require 'async/websocket/client'

# Um WebSocket da ponte de voz (#3530): o do áudio do motor ou o da OpenAI Realtime. Só roda dentro do laço de eventos
# da ponte (Async). HTTP/1.1 fixo: o WebSocket sobre HTTP/2 depende de o outro lado anunciar o suporte.
class Waha::Ligacoes::Ia::Conexao
  # O outro lado fechou com um código (Protocol::WebSocket::ClosedError traz o `code`).
  Fechada = Protocol::WebSocket::ClosedError

  def self.abrir(url, cabecalhos: nil)
    endpoint = Async::HTTP::Endpoint.parse(url, protocol: Async::HTTP::Protocol::HTTP11)
    new(Async::WebSocket::Client.connect(endpoint, headers: cabecalhos))
  end

  def initialize(websocket)
    @websocket = websocket
  end

  def enviar_json(mensagem)
    escrever(Protocol::WebSocket::TextMessage.generate(mensagem))
  end

  def enviar_audio(bytes)
    escrever(Protocol::WebSocket::BinaryMessage.new(bytes))
  end

  # A próxima mensagem: Hash (texto JSON), String binária (áudio) ou nil quando fechou.
  def ler
    mensagem = @websocket.read
    return if mensagem.nil?
    return mensagem.buffer.b if mensagem.is_a?(Protocol::WebSocket::BinaryMessage)

    JSON.parse(mensagem.buffer)
  rescue JSON::ParserError
    {}
  end

  def fechar
    @websocket.close unless @websocket.closed?
  rescue StandardError
    nil
  end

  private

  def escrever(mensagem)
    @websocket.write(mensagem)
    @websocket.flush
  end
end
