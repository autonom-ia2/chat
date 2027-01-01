# A credencial do proxy vai no corpo do pedido e volta em claro nas respostas do motor, na configuração da sessão (#1516) ou no teste
# do proxy (#4278). Se aparecer num erro (pedido ou resposta), não chega ao log. Incluído em Waha::Client.
module Waha::Client::SemCredencial
  private

  # Corta só depois de limpar: o corte no meio da senha deixaria um pedaço dela.
  def error_detail(response, body)
    "#{response.code}: #{scrub(scrub(response.body, body), parsed_or_nil(response))[0, 300]}"
  end

  def scrub(text, body)
    secrets = proxies_in(body).flat_map { |proxy| proxy.values_at(:password, :username) }.compact_blank.map(&:to_s)
    secrets.reduce(text.to_s) { |scrubbed, secret| scrubbed.gsub(secret, '[FILTERED]') }
  end

  def proxies_in(body)
    return [] unless body.is_a?(Hash)

    dados = body.with_indifferent_access
    [dados[:proxy], dados.dig(:config, :proxy)].grep(Hash)
  end
end
