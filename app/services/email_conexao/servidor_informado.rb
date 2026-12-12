# #3793: o servidor de e-mail (entrada e saída) que a pessoa informou, conferido antes de o painel conectar nele.
# O nome é resolvido UMA vez aqui, todo IP passa pela régua da rede interna (Rede::EnderecoInterno) e a conexão vai no
# IP conferido, com o nome mantido para o TLS (SNI e certificado). Sem segunda resolução não há troca de endereço no
# meio. Numa instalação própria com SAFE_FETCH_ALLOW_PRIVATE_NETWORK ligado, só o servidor da rede privada da empresa vale.
class EmailConexao::ServidorInformado
  class Recusado < StandardError; end

  # Net::IMAP no IP conferido.
  class Imap < Net::IMAP
    def initialize(host, ip:, **)
      @ip_conferido = ip
      super(host, **)
    end

    private

    def tcp_socket(_host, port) = super(@ip_conferido, port)
  end

  # Net::SMTP no IP conferido.
  class Smtp < Net::SMTP
    def initialize(address, port = nil, ip:, **)
      @ip_conferido = ip
      super(address, port, **)
    end

    private

    def tcp_socket(_address, port) = super(@ip_conferido, port)
  end

  def self.imap(host, **) = Imap.new(host.to_s.strip, ip: ip!(host), **)

  def self.smtp(host, port) = Smtp.new(host.to_s.strip, port, ip: ip!(host))

  # O nome que não resolve é servidor que não responde (SocketError, como antes); o que cai na rede interna é recusado.
  def self.ip!(host)
    ips = Resolv.getaddresses(host.to_s.strip).map { |ip| IPAddr.new(ip) }
    raise SocketError, 'getaddrinfo: no address' if ips.empty?
    raise Recusado if ips.any? { |ip| interno?(ip) }

    (ips.find(&:ipv4?) || ips.first).to_s
  rescue IPAddr::InvalidAddressError
    raise Recusado
  end

  # Com SAFE_FETCH_ALLOW_PRIVATE_NETWORK ligado, só a rede privada (RFC 1918 e fc00::/7) passa: é onde fica o servidor da
  # empresa numa instalação própria. Loopback, link-local e as faixas reservadas continuam recusados.
  def self.interno?(ip)
    nativo = ip.ipv4_mapped? ? ip.native : ip
    return false if SafeFetch.allow_private_network? && nativo.private?

    Rede::EnderecoInterno.ip?(ip)
  end
end
