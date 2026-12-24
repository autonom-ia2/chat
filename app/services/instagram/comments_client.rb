# Comentários do Instagram pela Graph do login do Instagram (#2196), com o token da caixa (Channel::Instagram):
# ler os comentários de uma mídia, responder em público, ocultar, apagar e responder no privado (Private Reply).
#
# - Ler, responder, ocultar e apagar pedem `instagram_business_manage_comments`; o privado vai pela API de mensagens
#   (`instagram_business_manage_messages`, a mesma do Direct da caixa), uma vez só, até 7 dias depois do comentário.
# - Devolve Meta::AdsGraphClient::Result: o mesmo `scope_error?` (10, 200–299), `token_invalid?` (190) e
#   `transient?` do cliente de anúncios, para quem chama separar falta de permissão de falha passageira.
# - O login do Instagram recebe o token na query. Por isso o log só leva o caminho, o HTTP e o código da Meta: nunca a
#   URL nem a mensagem de erro, que pode repetir o texto enviado (#2327).
# - O texto da resposta vai no corpo, nunca na query (#2327): a query fica na URL, e a URL vai a log, trace e span.
# https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/comment-moderation
class Instagram::CommentsClient
  TIMEOUT_SECONDS = 8
  PAGE_LIMIT = 25
  MAX_LIMIT = 50
  FIELDS = 'id,text,timestamp,hidden,from{id,username}'.freeze
  COMMENT_FIELDS = "#{FIELDS},replies{#{FIELDS}}".freeze
  Result = Meta::AdsGraphClient::Result
  # A Graph não respondeu (rede, 5xx, limite): quem roda em job sobe para o retry.
  class Unavailable < StandardError; end
  # Sem resposta da Meta: quem chama trata como "pode ter chegado" (http_code nil). Qualquer outro erro é nosso e sobe.
  NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Net::ProtocolError, Timeout::Error, EOFError,
                    SocketError, SystemCallError, OpenSSL::SSL::SSLError, Zlib::Error, HTTParty::Error].freeze

  # timeout: segundos de cada ida à Graph. Quem roda dentro da requisição com prazo curto passa um menor (a leitura da foto,
  # #2454: Crm::MetaAds::ComentariosIa::Foto::PRAZO_DA_META).
  def initialize(channel, timeout: TIMEOUT_SECONDS)
    @channel = channel
    @timeout = timeout
  end

  # Do mais novo para o mais velho (a ordem da Meta), até 50 por página.
  def comments(media_id, after: nil, limit: PAGE_LIMIT)
    request(:get, "#{media_id}/comments", { fields: COMMENT_FIELDS, limit: limit, after: after }.compact)
  end

  # As respostas de um comentário, para achar a que saiu sem confirmação (Instagram::RespostaPublica, #4059).
  def replies(comment_id)
    request(:get, "#{comment_id}/replies", { fields: FIELDS, limit: MAX_LIMIT })
  end

  # O @ de quem escreveu, para a resposta que veio sem `from`.
  def comment_username(comment_id)
    request(:get, comment_id.to_s, { fields: 'username' })
  end

  def comments_count(media_id)
    request(:get, media_id.to_s, { fields: 'comments_count' })
  end

  # A legenda do post, para a IA que cuida dos comentários (#2424).
  def caption(media_id)
    request(:get, media_id.to_s, { fields: 'caption' })
  end

  # A mídia do post, para a leitura da foto da IA que cuida dos comentários (#2454): a imagem, a capa do vídeo e os
  # filhos do carrossel.
  def media(media_id)
    request(:get, media_id.to_s, { fields: 'media_type,media_url,thumbnail_url,children{media_type,media_url,thumbnail_url}' })
  end

  # Um comentário só, com a mídia dele: quem age confere que ele é do anúncio; o webhook lê o texto aqui. `hidden`: a
  # conversa do comentário mostra se ele está escondido (#2215).
  def comment(comment_id)
    request(:get, comment_id.to_s, { fields: 'id,text,timestamp,hidden,parent_id,from{id,username},media{id}' })
  end

  # Em formulário: com JSON, a Graph do login do Instagram recusou a resposta em produção (400, código 24, #2330).
  def reply(comment_id, text)
    request(:post, "#{comment_id}/replies", {}, body: { message: text })
  end

  def hide(comment_id, hidden:)
    request(:post, comment_id.to_s, { hide: hidden })
  end

  def delete(comment_id)
    request(:delete, comment_id.to_s, {})
  end

  # → { recipient_id, message_id }: o IGSID de quem comentou e a mensagem no Direct. message: o texto, ou a mensagem como a
  # Meta recebe (com botões, #3306).
  def private_reply(comment_id, message)
    direct({ comment_id: comment_id }, message.is_a?(Hash) ? message : { text: message })
  end

  # Uma mensagem no Direct de quem já tocou ou respondeu (#3306): a mesma API, para o IGSID da pessoa.
  def send_message(recipient_id, message)
    direct({ id: recipient_id }, message)
  end

  # Se a pessoa segue o perfil da caixa (#3306): `is_user_follow_business`, que só vem de quem já falou com a conta.
  def follows_business(recipient_id)
    request(:get, recipient_id.to_s, { fields: 'is_user_follow_business' })
  end

  # Os campos do perfil de quem já escreveu à conta (#4009). Antes disso a Meta recusa com 230.
  def profile(recipient_id)
    request(:get, recipient_id.to_s, { fields: Instagram::PerfilDaPessoa::CAMPOS.join(',') })
  end

  # O @ do perfil da caixa, que o canal não guarda.
  def username
    request(:get, @channel.graph_node.to_s, { fields: 'username' })
  end

  private

  def direct(recipient, message)
    request(:post, "#{@channel.messages_node}/messages", {},
            body: { recipient: recipient, message: message }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def request(verb, path, query, **)
    response = HTTParty.public_send(verb, "#{base_uri}/#{path}", query: query.merge(access_token: @channel.access_token),
                                                                 timeout: @timeout, **)
    log_failure(verb, path, build_result(response))
  rescue *NETWORK_ERRORS => e
    log_failure(verb, path, Result.new(ok: false, http_code: nil, data: nil, error_code: nil, error_message: e.class.name))
  end

  def build_result(response)
    body = JSON.parse(response.body.to_s)
    return Result.new(ok: true, http_code: response.code, data: body) if response.success? && body.is_a?(Hash)

    error = body.is_a?(Hash) ? body['error'].to_h : {}
    Result.new(ok: false, http_code: response.code, data: nil, error_code: error['code'], error_subcode: error['error_subcode'],
               error_message: sanitize(error['message'].presence || "HTTP #{response.code}"))
  rescue JSON::ParserError
    Result.new(ok: false, http_code: response.code, data: nil, error_code: nil, error_message: "HTTP #{response.code}")
  end

  def log_failure(verb, path, result)
    return result if result.ok

    Rails.logger.warn("[InstagramComments] #{verb.to_s.upcase} #{path} http=#{result.http_code.inspect} " \
                      "code=#{result.error_code.inspect}")
    result
  end

  def sanitize(text)
    text.to_s.gsub(Meta::ConversionsApiClient::SENSITIVE_PATTERN, '<REDACTED>')
  end

  def base_uri
    @channel.graph_base_uri
  end
end
