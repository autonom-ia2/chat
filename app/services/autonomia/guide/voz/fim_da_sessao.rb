# Encerra na OpenAI uma sessão de voz do Guia e lê quantos segundos ela cobrou (#4086).
#
# O servidor entra na sessão que o navegador abriu, pede o fim e espera o uso final. Não há caminho por HTTP: o
# `hangup` da API responde 200 e não encerra sessão de navegador (prova de 23/12/2026).
class Autonomia::Guide::Voz::FimDaSessao
  # Não deu para falar com a OpenAI agora: vale tentar de novo.
  class Falhou < StandardError; end

  # Medido: 1,5 s do pedido ao uso final.
  PRAZO = 10
  NAO_EXISTE_MAIS = 404

  def initialize(sessao)
    @sessao = sessao
  end

  # -> os segundos cobrados, ou nil quando não há mais o que perguntar: a sessão já acabou (a OpenAI encerra sozinha a
  # aba morta, em cerca de 30 s) ou a chave que a abriu não está mais na conta.
  def segundos
    chave = credencial
    return if chave.nil?

    # Só aqui: o web e o worker não carregam a async ao subir (config/initializers/ponte_de_voz.rb).
    require 'async/http/endpoint'
    require 'async/websocket/client'
    encerrar(chave)
  rescue ::Crm::Ai::ApiBaseGuard::BlockedError => e
    # Pode ser só o DNS fora do ar por um instante.
    raise Falhou, e.message
  end

  private

  def credencial
    chave = ::Crm::Ai::CredentialResolver.new(account: @sessao.account).resolve
    chave if chave && chave[:source].to_s == @sessao.origem_da_chave
  end

  def encerrar(chave)
    base = ::Crm::Ai::ApiBaseGuard.validate!(chave[:api_base]).sub('https://', 'wss://')
    endereco = ::Async::HTTP::Endpoint.parse("#{base}#{::Autonomia::Guide::Voz::SessaoLive::CAMINHO}/#{@sessao.sessao_id}/attach",
                                             protocol: ::Async::HTTP::Protocol::HTTP11)
    Sync { |tarefa| tarefa.with_timeout(PRAZO) { pedir_o_fim(endereco, chave) } }
  rescue ::Async::WebSocket::ConnectionError => e
    raise Falhou, e.class.name unless e.response&.status == NAO_EXISTE_MAIS
  rescue ::Async::TimeoutError, ::Protocol::WebSocket::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError => e
    raise Falhou, e.class.name
  end

  def pedir_o_fim(endereco, chave)
    ::Async::WebSocket::Client.connect(endereco, headers: [['authorization', "Bearer #{chave[:api_key]}"]]) do |conexao|
      conexao.write(::Protocol::WebSocket::TextMessage.generate({ type: 'session.close' }))
      conexao.flush
      uso_final(conexao)
    end
  end

  def uso_final(conexao)
    while (mensagem = conexao.read)
      evento = JSON.parse(mensagem.buffer)
      return evento.dig('usage', 'seconds') if evento['type'] == 'session.closed'
    end
    raise Falhou, 'fechou_sem_uso'
  end
end
