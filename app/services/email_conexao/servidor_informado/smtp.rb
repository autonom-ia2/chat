require 'net/smtp'

# #3793: Net::SMTP no IP que o EmailConexao::ServidorInformado conferiu, com o nome mantido para o TLS.
class EmailConexao::ServidorInformado::Smtp < Net::SMTP
  def initialize(address, port = nil, ip:, **)
    @ip_conferido = ip
    super(address, port, **)
  end

  private

  def tcp_socket(_address, port) = super(@ip_conferido, port)
end
