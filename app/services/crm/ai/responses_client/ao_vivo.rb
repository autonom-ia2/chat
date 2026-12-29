# A IDA AO MODELO COM A RESPOSTA CHEGANDO AOS POUCOS (#4083). Só roda quando quem chama passa `ouvinte:` ao
# `create_with_tool_executor` (o Guia, `Autonomia::Guide::AoVivo`); sem ele, a ida é a de sempre, byte a byte.
#
# O ouvinte fica sabendo do que chega, na ordem: `nova_rodada` (uma ida saiu, inclusive a que repete uma que caiu),
# `ferramenta(nome)` (o modelo começou a pedir uma), `argumentos(pedaco)` (os campos dela, crus), `nova_mensagem(comentario:)`
# (`comentario`: não é a resposta final) e `texto(pedaco)` (o texto cru do modelo).
#
# No fim, a ida devolve o mesmo que a de sempre: `Resposta` tem o código, o corpo e os cabeçalhos que o resto do
# cliente já lê. As novas tentativas, o erro e o consumo seguem os de sempre.
module Crm::Ai::ResponsesClient::AoVivo
  Resposta = Struct.new(:code, :parsed_response, :headers) do
    def success? = code.to_i.between?(200, 299)
  end

  private

  def ida(body, ouvinte:, timeout:, operation:, started_at:)
    if ouvinte && !@sem_ao_vivo
      resposta = post_ao_vivo(body, ouvinte: ouvinte, timeout: timeout, operation: operation, started_at: started_at)
      return resposta unless recusou_ao_vivo?(resposta)

      @sem_ao_vivo = true
    end
    post_responses(body, timeout: timeout, operation: operation, started_at: started_at)
  end

  def post_ao_vivo(body, ouvinte:, timeout:, operation:, started_at:)
    # Sem `include_obfuscation`: são caracteres a mais em cada pedaço, que ninguém lê.
    corpo = body.merge(stream: true, stream_options: { include_obfuscation: false }).to_json
    with_timeout_guard(operation: operation, model: body[:model], started_at: started_at) do
      tentativa_ao_vivo(corpo, timeout: timeout, ouvinte: ouvinte)
    end
  rescue Crm::Ai::ResponsesClient::Error => e
    log_exception(operation, e, model: body[:model], started_at: started_at) unless e.message.start_with?('network_timeout:')
    raise
  end

  # O mesmo teto de relógio da `tentativa`, para a ida inteira. Repetir é seguro: as ferramentas só rodam com a resposta
  # completa, e `nova_rodada` faz o texto recomeçar do zero.
  def tentativa_ao_vivo(corpo, timeout:, ouvinte:)
    ouvinte.nova_rodada
    leitura = Crm::Ai::ResponsesClient::LeituraAoVivo.new(ouvinte)
    cabecalhos = auth_headers.merge('Accept' => 'text/event-stream', 'Accept-Encoding' => 'identity')
    codigo_http = nil
    recebidos = {}
    # Sai assim que a resposta termina. Esperar a conexão fechar poria a resposta pronta em risco: a rede que caísse ali
    # faria repetir, e cobrar de novo, o que já chegou.
    catch(:terminou) do
      Timeout.timeout(timeout, Crm::Ai::ResponsesClient::AttemptTimeout) do
        resposta = HTTParty.post("#{api_base}/v1/responses", headers: cabecalhos, timeout: timeout, max_retries: 0,
                                                             stream_body: true, body: corpo) do |pedaco|
          recebidos = pedaco.http_response
          leitura.receber(pedaco)
          throw :terminou if leitura.terminou?
        end
        codigo_http = resposta.code.to_i
        recebidos = resposta.headers
      end
    end
    Resposta.new(*leitura.resultado(codigo_http), recebidos)
  end

  # A chave da conta pode não ter permissão para receber aos poucos (a OpenAI pede a organização verificada em alguns
  # modelos) e responde 400 apontando o `stream`. A pessoa não tem o que fazer: a ida é refeita do jeito de sempre.
  def recusou_ao_vivo?(resposta)
    return false unless resposta.code == 400 && resposta.parsed_response.is_a?(Hash)

    %w[stream stream_options stream_options.include_obfuscation].include?(resposta.parsed_response.dig('error', 'param'))
  end
end
