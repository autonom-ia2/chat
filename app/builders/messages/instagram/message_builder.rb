class Messages::Instagram::MessageBuilder < Messages::Instagram::BaseMessageBuilder
  META_FORA_DO_AR = [HTTParty::Error, SocketError, Timeout::Error, SystemCallError, IOError, OpenSSL::SSL::SSLError].freeze

  def initialize(messaging, inbox, outgoing_echo: false)
    super(messaging, inbox, outgoing_echo: outgoing_echo)
  end

  private

  # Fork (upgrade 4.20.1, #3120): no Unified Login ID aliases here (#16647); the lookup stays on this inbox (#2781).

  def get_story_object_from_source_id(source_id)
    url = "#{base_uri}/#{source_id}?fields=story,from&access_token=#{@inbox.channel.access_token}"

    response = consultar_story(url)
    return if response.nil?

    return JSON.parse(response.body).with_indifferent_access if response.success?

    # Create message first if it doesn't exist
    @message ||= conversation.messages.create!(message_params)
    handle_error_response(response)
    nil
  rescue JSON::ParserError => e
    # A Meta respondeu uma página de erro no lugar do JSON.
    Rails.logger.error("[InstagramStoryFetchError]: #{e.class}")
    nil
  end

  # A Meta fora do ar não apaga a mensagem: a menção entra com o link. O log não leva o endereço, que tem o token.
  def consultar_story(url)
    HTTParty.get(url)
  rescue *META_FORA_DO_AR => e
    Rails.logger.error("[InstagramStoryFetchError]: #{e.class}")
    nil
  end

  def handle_error_response(response)
    parsed_response = JSON.parse(response.body)
    error_code = parsed_response.dig('error', 'code')

    # https://developers.facebook.com/docs/messenger-platform/error-codes
    # Access token has expired or become invalid.
    channel.authorization_error! if error_code == 190

    # There was a problem scraping data from the provided link.
    # https://developers.facebook.com/docs/graph-api/guides/error-handling/ search for error code 1609005
    story_apagado(@message) if error_code == STORY_APAGADO

    Rails.logger.error("[InstagramStoryFetchError]: #{parsed_response.dig('error', 'message')} #{error_code}")
  end

  def base_uri
    @inbox.channel.graph_base_uri
  end
end
