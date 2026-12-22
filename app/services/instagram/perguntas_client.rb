# As perguntas prontas do Direct (a Meta chama de ice breakers) de uma caixa do Instagram (#4012): ler, publicar e apagar.
#
# - Os dois logins usam o mesmo caminho, no `me` do token da caixa: o perfil do Instagram (login do Instagram) ou a Página
#   (login do Facebook). Na Página, `platform=instagram` vai sempre na query: sem ele a Meta mexe nas perguntas do Messenger.
# - `publicar` troca tudo o que havia, em todos os idiomas. Quem chama lê e guarda antes (Instagram::Portas::Perguntas).
# - Devolve Meta::AdsGraphClient::Result, como o Instagram::CommentsClient, e trata o segredo do mesmo jeito: o token vai na
#   query, e o log só leva o HTTP e o código da Meta.
# - A Meta documenta 10 chamadas a cada 10 minutos por Página.
# https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-instagram-login/messaging-api/ice-breakers
# https://developers.facebook.com/documentation/business-messaging/instagram-messaging/features/ice-breakers
class Instagram::PerguntasClient
  PLATAFORMA = 'instagram'.freeze
  CAMPO = 'ice_breakers'.freeze
  PRAZO = 6
  Result = Meta::AdsGraphClient::Result

  def initialize(channel, timeout: PRAZO)
    @channel = channel
    @timeout = timeout
  end

  # data → a resposta como veio. Quem entende o formato é Instagram::Portas::Grupos.
  def ler
    request(:get, { fields: CAMPO })
  end

  # grupos: [{ 'call_to_actions' => [{ 'question', 'payload' }], 'locale' => 'default' }]
  def publicar(grupos)
    request(:post, {}, { platform: PLATAFORMA, ice_breakers: grupos })
  end

  def apagar
    request(:delete, {}, { fields: [CAMPO] })
  end

  private

  def request(verb, query, corpo = nil)
    opcoes = { query: query.merge(da_pagina).merge(access_token: @channel.access_token), timeout: @timeout,
               body: corpo&.to_json, headers: ({ 'Content-Type' => 'application/json' } if corpo) }.compact
    log_failure(verb, build_result(HTTParty.public_send(verb, "#{@channel.graph_base_uri}/me/messenger_profile", opcoes)))
  rescue *Instagram::CommentsClient::NETWORK_ERRORS => e
    log_failure(verb, Result.new(ok: false, http_code: nil, data: nil, error_code: nil, error_message: e.class.name))
  end

  def da_pagina
    @channel.facebook_login? ? { platform: PLATAFORMA } : {}
  end

  def build_result(response)
    body = JSON.parse(response.body.to_s)
    return Result.new(ok: true, http_code: response.code, data: body) if response.success? && body.is_a?(Hash)

    error = body.is_a?(Hash) ? body['error'].to_h : {}
    Result.new(ok: false, http_code: response.code, data: nil, error_code: error['code'], error_subcode: error['error_subcode'],
               error_message: "HTTP #{response.code}")
  rescue JSON::ParserError
    Result.new(ok: false, http_code: response.code, data: nil, error_code: nil, error_message: "HTTP #{response.code}")
  end

  def log_failure(verb, result)
    return result if result.ok

    Rails.logger.warn("[InstagramPerguntas] #{verb.to_s.upcase} channel=#{@channel.id} http=#{result.http_code.inspect} " \
                      "code=#{result.error_code.inspect}")
    result
  end
end
