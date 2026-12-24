# Cria a sessão de voz do Guia na OpenAI (#4086, GPT-Live por WebRTC).
#
# O navegador manda a oferta dele (SDP), o servidor cria a sessão com a chave da conta e devolve a resposta: a chave
# nunca sai daqui, e o áudio vai direto do navegador para a OpenAI, sem passar por nós nem ser gravado.
#
# A delegação é `client`: quando a pessoa pede algo, o navegador recebe o aviso e chama o `guide/chat` do texto. É o
# mesmo Guia, com a mesma conversa, permissão, desfazer e "sem volta só com o toque".
class Autonomia::Guide::Voz::SessaoLive
  class Falhou < StandardError; end

  MODELO = 'gpt-live-1.2'.freeze
  VOZ = 'bossa'.freeze
  # `high` responde um pouco antes, mas atropelou quem fez pausa no meio da frase (prova de 23/12/2026).
  VONTADE_DE_FALAR = 'medium'.freeze
  CAMINHO = '/v1/live/sessions'.freeze
  # Dentro dos 15 s da requisição. Medido: a sessão nasce em cerca de 1 s.
  PRAZO = 8

  # O que o navegador manda e recebe pelo canal de dados. A instrução da voz não vai para a tela.
  PODE_MANDAR = %w[session.commentary.append session.instructions.append session.close].freeze
  PODE_RECEBER = %w[session.started session.input_transcript.delta session.output_transcript.delta session.delegation.created
                    session.usage.updated session.closed error].freeze

  Aberta = Struct.new(:id, :sdp, :origem_da_chave, keyword_init: true)

  def initialize(account:)
    @account = account
  end

  # -> Aberta. Levanta `Falhou`: a tela segue pelo texto.
  def abrir(sdp:, historico: [], locale: I18n.locale)
    credencial = ::Crm::Ai::CredentialResolver.new(account: @account).resolve
    raise Falhou, 'sem_chave' if credencial.blank?

    dados = pedir(corpo(sdp, historico, locale), credencial)
    id = dados.dig('session', 'id')
    sdp_de_volta = dados.dig('transport', 'sdp')
    raise Falhou, 'resposta_incompleta' if id.blank? || sdp_de_volta.blank?

    Aberta.new(id: id, sdp: sdp_de_volta, origem_da_chave: credencial[:source])
  end

  private

  def pedir(corpo, credencial)
    Timeout.timeout(PRAZO, Falhou, 'prazo') do
      base = ::Crm::Ai::ApiBaseGuard.validate!(credencial[:api_base])
      resposta = HTTParty.post("#{base}#{CAMINHO}", body: corpo.to_json, timeout: PRAZO, max_retries: 0, follow_redirects: false,
                                                    headers: { 'Authorization' => "Bearer #{credencial[:api_key]}",
                                                               'Content-Type' => 'application/json' })
      raise Falhou, "http_#{resposta.code}" unless resposta.success?

      # O corpo só é lido como JSON aqui.
      resposta.parsed_response.to_h
    end
  rescue ::Crm::Ai::ApiBaseGuard::BlockedError, HTTParty::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError,
         Net::OpenTimeout, Net::ReadTimeout, JSON::ParserError => e
    raise Falhou, e.class.name
  end

  def corpo(sdp, historico, locale)
    { session: { model: MODELO, instructions: ::Autonomia::Guide::Voz::Instrucao.texto(locale),
                 input: ::Autonomia::Guide::Voz::Instrucao.conversa(historico), speech_eagerness: VONTADE_DE_FALAR,
                 audio: { output: { voice: VOZ } }, delegation: { type: 'client' },
                 client: { data_channel: { allowed_client_events: PODE_MANDAR,
                                           allowed_server_events: PODE_RECEBER.map { |tipo| { type: tipo } } } } },
      transport: { type: 'webrtc', sdp: sdp } }
  end
end
