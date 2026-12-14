# A régua de "rede interna" para tudo que sai do servidor por um endereço escrito pela conta: o webhook da Automação,
# a consulta de fora, as ferramentas prontas e o servidor de e-mail informado (#3793). Privado, loopback, link-local
# (com o metadata da nuvem) e as faixas que o SsrfFilter recusa (multicast, reservadas, de teste, Teredo, 6to4...), mais
# o IPv4 antigo dentro de IPv6 (::/96) e o NAT64 (64:ff9b::/96).
module Rede::EnderecoInterno
  RESERVADOS = (::SsrfFilter::IPV4_BLACKLIST + ::SsrfFilter::IPV6_BLACKLIST +
                %w[::/96 ::/128 64:ff9b::/96].map { |faixa| IPAddr.new(faixa) }).freeze

  # O IPv4 escrito dentro de um IPv6 (::ffff:10.0.0.1) é conferido como o IPv4 que ele é.
  def self.ip?(endereco)
    ip = endereco.ipv4_mapped? ? endereco.native : endereco
    ip.private? || ip.loopback? || ip.link_local? || RESERVADOS.any? { |faixa| faixa.family == ip.family && faixa.include?(ip) }
  end
end
