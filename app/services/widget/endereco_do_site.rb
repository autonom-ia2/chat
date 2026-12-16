# O site de um endereço (o `website_url` do canal, a origem do sinal) e a pergunta "é o mesmo site?" (#3931). A mesma regra
# da tela (canais/conectar/site/enderecoDoSite.js): vale o domínio, sem o www, com ou sem https, com caminho ou não.
module Widget::EnderecoDoSite
  # O que o Addressable lança com endereço que não dá para ler ("loja exemplo", porta que não é número, `%E0` no domínio).
  ILEGIVEL = [Addressable::URI::InvalidURIError, ArgumentError, Encoding::CompatibilityError, Addressable::IDNA::PunycodeBadInput,
              Addressable::IDNA::PunycodeBigOutput, Addressable::IDNA::PunycodeOverflow].freeze

  module_function

  # -> "loja.com.br", ou nil quando não dá para ler.
  def site(endereco)
    escrito = endereco.to_s.strip
    uri = Addressable::URI.parse(escrito.include?('://') ? escrito : "https://#{escrito}")
    uri.normalized_host.to_s.delete_prefix('www.').presence
  rescue *ILEGIVEL
    nil
  end

  # O mesmo, para a pessoa ler: o domínio com acento ("padão.com.br") viaja como "xn--...".
  def para_ler(endereco)
    onde = site(endereco)
    onde && Addressable::IDNA.to_unicode(onde)
  end

  # O mesmo domínio, ou uma parte dele: "blog.loja.com.br" é de "loja.com.br"; "naoeloja.com.br" não é.
  def mesmo_site?(visto, do_canal)
    onde = site(visto)
    dono = site(do_canal)
    return false if onde.nil? || dono.nil?

    onde == dono || onde.end_with?(".#{dono}")
  end
end
