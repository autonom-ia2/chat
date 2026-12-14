require 'uri'

module Waha
  # Cliente HTTP fino do motor externo (WAHA). Autentica via X-Api-Key. Levanta
  # Waha::Client::Error em qualquer falha, com status + corpo para diagnóstico.
  class Client
    # status: o código HTTP quando a WAHA respondeu; nil quando não houve resposta (conexão, timeout).
    # motivo: o `error` do corpo da resposta, quando o motor diz por que recusou (ex.: o 409 da espera, #3512).
    class Error < StandardError
      attr_reader :status, :motivo

      def initialize(message = nil, status: nil, motivo: nil)
        super(message)
        @status = status
        @motivo = motivo
      end
    end

    # A resposta não chegou: não dá para saber se o motor executou o pedido.
    class Timeout < Error; end
    # O recurso não existe no motor (ex.: sessão já apagada).
    class NotFound < Error; end
    # Resposta 2xx com corpo que não é JSON: o motor executou o pedido, mas o resultado não dá para ler (#1453). Continua
    # sendo Error para quem já trata Error; o envio do WhatsApp API a trata como incerta.
    class InvalidResponse < Error; end

    DEFAULT_TIMEOUT = 20
    # Consulta feita dentro de um pedido de tela: ela prende uma linha do servidor web enquanto o motor não responde.
    LIMITE_DA_TELA = { timeout: 3, max_retries: 0 }.freeze

    include Waha::Client::FotoDePerfil
    prepend Waha::Client::SemIpNaoLiga

    def initialize(config: Waha::Config)
      @base = config.api_url
      @key = config.api_key
    end

    # ---- SESSÕES ----
    def create_session(name, start: true, config: {}, apps: nil)
      payload = { name: name, start: start, config: config }
      payload[:apps] = apps if apps.present?
      post('/api/sessions', payload)
    end

    # O próprio motor espera até 3 s pelos dados do aparelho antes de responder a esta consulta. O limite da tela fica acima disso.
    LIMITE_DA_SESSAO = { timeout: 5, max_retries: 0 }.freeze

    # limite: LIMITE_DA_SESSAO quando a consulta é feita dentro de um pedido de tela.
    def get_session(name, **limite)
      get("/api/sessions/#{name}", **limite)
    end

    # Sem `apps`, a chave não vai no corpo e o motor mantém os apps da sessão (verificado no motor em 14/10/2026).
    # `apps: nil` também omite: null no JSON não é um pedido seguro.
    def update_session(name, config:, apps: nil)
      body = { config: config }
      body[:apps] = apps unless apps.nil?
      put("/api/sessions/#{name}", body)
    end

    def list_sessions(all: true, **limite)
      get("/api/sessions?all=#{all}", **limite)
    end

    def start_session(name, timeout: DEFAULT_TIMEOUT)
      post("/api/sessions/#{name}/start", timeout: timeout)
    end

    # Para a sessão sem desvincular o aparelho (diferente de logout): o start depois religa sem novo QR.
    def stop_session(name)
      post("/api/sessions/#{name}/stop")
    end

    def restart_session(name)
      post("/api/sessions/#{name}/restart")
    end

    def logout_session(name)
      post("/api/sessions/#{name}/logout")
    end

    def delete_session(name)
      delete("/api/sessions/#{name}")
    end

    # O motor segura este pedido por até 10 s quando a sessão não está esperando leitura, e quem pede é uma tela que repete a
    # consulta: sem limite curto, poucas abas abertas prendem todas as linhas do servidor web.
    QR_TIMEOUT = 3

    # QR como valor cru (string) — { "value": "..." }. O proxy de imagem fica no controller.
    # Só com a sessão em SCAN_QR_CODE. O limite cobre a que sai desse estado entre a consulta e este pedido. Sem
    # `max_retries: 0`, o Net::HTTP repete sozinho o GET sem resposta, e a espera dobra.
    def qr_value(name)
      get("/api/#{name}/auth/qr?format=raw", timeout: QR_TIMEOUT, max_retries: 0)
    end

    # QR como bytes PNG (para o controller repassar como imagem).
    def qr_image(name)
      raw_get("/api/#{name}/auth/qr")
    end

    # Código de pareamento (alternativa ao QR): o celular digita o código em "Conectar com número de telefone".
    def request_pairing_code(name, phone:)
      post("/api/#{name}/auth/request-code", { phoneNumber: phone })
    end

    # Limite de conversas novas do número no ciclo atual (WhatsApp Híbrido, chat#1067).
    def capping(session, **limite)
      get("/api/sessions/#{session}/capping", **limite)
    end

    # Limite temporário de conversas novas pelos aparelhos conectados (WhatsApp Híbrido, chat#1480).
    # Só informativo na aba: timeout curto, sem repetir, para não segurar a tela.
    TIMELOCK_TIMEOUT = 5

    def timelock(session)
      get("/api/sessions/#{session}/timelock", timeout: TIMELOCK_TIMEOUT, max_retries: 0)
    end

    # "digitando…" antes do envio (WhatsApp Híbrido, chat#1067).
    def start_typing(session:, chat_id:, timeout: DEFAULT_TIMEOUT)
      post('/api/startTyping', { session: session, chatId: chat_id }, timeout: timeout)
    end

    def stop_typing(session:, chat_id:, timeout: DEFAULT_TIMEOUT)
      post('/api/stopTyping', { session: session, chatId: chat_id }, timeout: timeout)
    end

    # Lida (tiques azuis) das mensagens não lidas do chat (#1702). Sem messageIds: o motor marca todas as não lidas do
    # chat (o filtro por id só existe nos motores NOWEB e GOWS). https://waha.devlike.pro/docs/how-to/send-messages/
    def send_seen(session:, chat_id:, timeout: DEFAULT_TIMEOUT)
      post('/api/sendSeen', { session: session, chatId: chat_id }, timeout: timeout)
    end

    # ---- ENVIO DIRETO (WhatsApp Híbrido, chat#1067) ----
    # O id é gerado antes do envio para a mensagem já ter identidade quando o eco da Meta chegar.
    def new_message_id(session)
      get("/api/#{session}/new-message-id")['id']
    end

    # reply_to (chat#1709, fase 3): o id físico da mensagem citada (só o id, sem "true_<chat>_"). nil = a chave não vai
    # no corpo, e o pedido fica igual ao de antes.
    def send_text(session:, chat_id:, text:, id:, reply_to: nil)
      post('/api/sendText', with_reply_to({ session: session, chatId: chat_id, text: text, id: id }, reply_to))
    end

    # kind: sendImage | sendFile | sendVoice | sendVideo. media: { file: { url:, mimetype:, filename: }, caption:, reply_to: }
    # (`reply_to`, chat#1709 fase 3: o id físico da mensagem citada; sem ele, o pedido de antes).
    def send_media(kind, session:, chat_id:, id:, media:)
      body = { session: session, chatId: chat_id, file: media[:file], id: id }
      body[:caption] = media[:caption] if media[:caption].present?
      body[:convert] = true if %w[sendVoice sendVideo].include?(kind)
      post("/api/#{kind}", with_reply_to(body, media[:reply_to]))
    end

    # Uma mensagem guardada pelo motor, pelo id simples do WhatsApp (chat#1489). O GOWS guarda as recebidas: comprovado
    # em produção no spike de 15/10/2026 (6/6, a mais antiga com 7 dias). Sem mídia: só o texto e os metadados.
    GET_MESSAGE_TIMEOUT = 10

    def get_message(session, chat_id, id, download_media: false)
      get("/api/#{session}/chats/#{chat_id}/messages/#{id}?downloadMedia=#{download_media}", timeout: GET_MESSAGE_TIMEOUT)
    end

    # Reação (emoji) a uma mensagem (#1702). message_id no formato do WAHA ("true_<chatId>_<id>"); reaction vazia tira.
    def set_reaction(session:, message_id:, reaction:)
      put('/api/reaction', { session: session, messageId: message_id, reaction: reaction })
    end

    # ---- ENVIO NATIVO DE MENSAGEM RICA E AÇÕES (chat#1709): Waha::Client::RichSends ----
    include Waha::Client::RichSends
    # ---- AGENDA DO APARELHO (#1865): Waha::Client::Agenda ----
    include Waha::Client::Agenda
    # ---- PESSOAS DO GRUPO (#3329): Waha::Client::Grupos ----
    include Waha::Client::Grupos
    # ---- LIGAÇÕES DE VOZ PELO PAINEL (#3502): Waha::Client::Ligacoes ----
    include Waha::Client::Ligacoes
    # ---- ESPERA E PASSAGEM DA LIGAÇÃO (#3512): Waha::Client::Espera ----
    include Waha::Client::Espera

    # ---- APPS (conector de mensagens): Waha::Client::Apps ----
    include Waha::Client::Apps

    # timeout: segundos de espera desta consulta (quem chama dentro de um lote, como o cron de avisos, usa menos).
    # `max_retries: 0` (consulta dentro de um pedido de tela, #3564): o Net::HTTP não repete a leitura que estourou o
    # prazo, e a conexão cortada no meio chega como Timeout.
    def check_contact_exists(phone:, session:, timeout: DEFAULT_TIMEOUT, **)
      query = URI.encode_www_form(phone: phone, session: session)
      get("/api/contacts/check-exists?#{query}", timeout: timeout, **)
    end

    # Read-only capability probe. When the module is enabled but no App is configured
    # for the session, WAHA returns a structured 404 saying the App is not enabled.
    # When the module itself is disabled, Nest returns "Cannot GET ..." instead.
    def brazilian_phone_numbers_available?(session)
      path = "/api/apps/brazilian-phone-numbers/#{URI.encode_www_form_component(session)}/cache/stats"
      response = HTTParty.get("#{@base}#{path}", headers: headers, timeout: DEFAULT_TIMEOUT)
      return true if response.success? || response.code == 422
      return brazilian_phone_numbers_route_present?(response) if response.code == 404

      raise Error, "WAHA GET #{path} -> #{response.code}"
    rescue HTTParty::Error, SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED => e
      raise Error, "WAHA GET #{path} falhou: #{e.class}"
    end

    private

    def brazilian_phone_numbers_route_present?(response)
      body = response.parsed_response
      message = body.is_a?(Hash) ? body['message'].to_s : response.body.to_s
      message.include?("App 'brazilian-phone-numbers' is not enabled for session")
    end

    def headers
      { 'X-Api-Key' => @key, 'Content-Type' => 'application/json', 'Accept' => 'application/json' }
    end

    # `opcoes`: LIMITE_DA_TELA quando o pedido é feito dentro de um pedido de tela (o POST nunca é repetido pelo Net::HTTP).
    def post(path, body = nil, timeout: DEFAULT_TIMEOUT, **opcoes)
      request(:post, path, body, timeout: timeout, **opcoes)
    rescue SystemCallError, IOError, OpenSSL::SSL::SSLError => e
      sem_resposta!(:post, path, e, opcoes)
    end

    def get(path, timeout: DEFAULT_TIMEOUT, **opcoes)
      request(:get, path, timeout: timeout, **opcoes)
    rescue SystemCallError, IOError, OpenSSL::SSL::SSLError => e
      sem_resposta!(:get, path, e, opcoes)
    end

    # Sem a repetição do Net::HTTP, a conexão cortada no meio chega aqui. Para a tela, é o mesmo que o motor não responder.
    def sem_resposta!(metodo, path, erro, opcoes)
      raise erro unless opcoes[:max_retries]&.zero?

      raise Timeout, "WAHA #{metodo.upcase} #{path} sem resposta: #{erro.class}"
    end

    def put(path, body, timeout: DEFAULT_TIMEOUT)
      request(:put, path, body, timeout: timeout)
    end

    def delete(path)
      request(:delete, path)
    end

    def request(method, path, body = nil, timeout: DEFAULT_TIMEOUT, **)
      response = HTTParty.public_send(
        method, "#{@base}#{path}",
        headers: headers, body: body.nil? ? nil : body.to_json, timeout: timeout, **
      )
      unless response.success?
        error_class = response.code == 404 ? NotFound : Error
        mensagem = "WAHA #{method.upcase} #{path} -> #{error_detail(response, body)}"
        raise error_class.new(mensagem, status: response.code, motivo: motivo_do_corpo(response))
      end

      response.parsed_response
    rescue JSON::ParserError
      # A mensagem do erro de JSON traz um pedaço do corpo (pode ter credencial): só a classe.
      raise InvalidResponse, "WAHA #{method.upcase} #{path} resposta inválida (JSON::ParserError)"
    rescue Net::ReadTimeout => e
      raise Timeout, "WAHA #{method.upcase} #{path} sem resposta: #{scrub(e.message, body)}"
    rescue HTTParty::Error, SocketError, Net::OpenTimeout, Errno::ECONNREFUSED => e
      raise Error, "WAHA #{method.upcase} #{path} falhou: #{scrub(e.message, body)}"
    end

    def error_detail(response, body)
      scrub(scrub("#{response.code}: #{response.body.to_s[0, 300]}", body), parsed_or_nil(response))
    end

    def motivo_do_corpo(response)
      corpo = parsed_or_nil(response)
      corpo['error'].to_s.presence if corpo.is_a?(Hash)
    end

    def parsed_or_nil(response)
      response.parsed_response
    rescue StandardError
      nil
    end

    # A credencial do proxy da sessão (#1516) vai no corpo do pedido e volta em claro nas respostas do motor: se aparecer
    # num erro (pedido ou resposta), não chega ao log.
    def scrub(text, body)
      proxy = body.is_a?(Hash) ? body.with_indifferent_access.dig(:config, :proxy) : nil
      secrets = proxy.is_a?(Hash) ? proxy.values_at(:password, :username).compact_blank.map(&:to_s) : []
      secrets.reduce(text.to_s) { |scrubbed, secret| scrubbed.gsub(secret, '[FILTERED]') }
    end

    # GET cru (bytes) para imagens.
    def raw_get(path)
      response = HTTParty.get("#{@base}#{path}", headers: { 'X-Api-Key' => @key }, timeout: DEFAULT_TIMEOUT)
      raise Error, "WAHA GET #{path} -> #{response.code}" unless response.success?

      { body: response.body, content_type: response.headers['content-type'] }
    rescue HTTParty::Error, SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED => e
      raise Error, "WAHA GET #{path} falhou: #{e.message}"
    end
  end
end
