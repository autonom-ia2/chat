# Lê os eventos que a OpenAI manda enquanto escreve (server-sent events) e avisa o ouvinte (#4083). Uma por tentativa.
#
# Os bytes chegam cortados em qualquer ponto, inclusive no meio de um acento: aqui eles se juntam até a linha fechar.
# Quando o que veio não é uma lista de eventos (erro HTTP, ou um endereço que ignora o `stream`), o corpo é lido inteiro
# no fim, como a ida de sempre.
class Crm::Ai::ResponsesClient::LeituraAoVivo
  DADO = 'data:'.freeze
  # O erro que chega no meio do caminho não tem código HTTP. Estes são os equivalentes, para as novas tentativas valerem
  # as mesmas regras. O que não está aqui é erro do pedido (400) e não se repete.
  CODIGOS = { 'server_error' => 500, 'rate_limit_exceeded' => 429, 'insufficient_quota' => 429 }.freeze
  # A conexão fechou sem a resposta terminar.
  CORTADA = [502, { 'error' => { 'code' => 'stream_interrompido', 'message' => 'stream_interrompido' } }].freeze

  def initialize(ouvinte)
    @ouvinte = ouvinte
    @buffer = ''.b
    @corpo = ''.b
    @dados = []
  end

  # `pedaco`: o `HTTParty::ResponseFragment`.
  def receber(pedaco)
    bytes = pedaco.to_s.b
    return @corpo << bytes unless eventos?(pedaco)

    @buffer << bytes
    while (fim = @buffer.index("\n"))
      linha(@buffer.slice!(0..fim).chomp.force_encoding(Encoding::UTF_8))
    end
  end

  # -> [código HTTP, corpo já lido]
  def resultado(codigo_http)
    return @final || CORTADA if @eventos

    corpo = json(@corpo)
    # Um 200 que não dá para ler não é resposta: vale como a conexão cortada, que se repete.
    corpo.nil? && codigo_http == 200 ? CORTADA : [codigo_http, corpo]
  end

  # A resposta já chegou inteira: não há mais o que esperar da conexão.
  def terminou? = @final.present?

  private

  def eventos?(pedaco)
    return @eventos unless @eventos.nil?

    @eventos = pedaco.code.to_i == 200 && pedaco.http_response['content-type'].to_s.start_with?('text/event-stream')
  end

  # Uma linha vazia fecha o evento. Só os dados interessam: o tipo vem dentro deles.
  def linha(texto)
    return @dados << texto.delete_prefix(DADO).strip if texto.start_with?(DADO)
    return unless texto.empty? && @dados.any?

    evento = json(@dados.join("\n"))
    @dados.clear
    evento(evento) if evento.is_a?(Hash)
  end

  def evento(evento)
    case evento['type']
    when 'response.output_text.delta' then @ouvinte.texto(evento['delta'].to_s)
    when 'response.function_call_arguments.delta' then @ouvinte.argumentos(evento['delta'].to_s)
    when 'response.output_item.added' then item(evento['item'].to_h)
    when 'response.completed', 'response.incomplete' then @final = [200, evento['response']]
    when 'response.failed' then falhou(evento.dig('response', 'error').to_h)
    when 'error' then falhou({ 'code' => 'server_error' }.merge(evento.slice('code', 'message').compact))
    end
  end

  def item(item)
    case item['type']
    when 'message' then @ouvinte.nova_mensagem(comentario: item['phase'] == 'commentary')
    when 'function_call' then @ouvinte.ferramenta(item['name'].to_s)
    when 'web_search_call' then @ouvinte.ferramenta('web_search')
    end
  end

  def falhou(erro)
    @final = [CODIGOS.fetch(erro['code'].to_s, 400), { 'error' => erro }]
  end

  def json(texto)
    JSON.parse(texto.dup.force_encoding(Encoding::UTF_8))
  rescue JSON::ParserError
    nil
  end
end
