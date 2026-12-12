require 'net/imap'

# #3793: Net::IMAP no IP que o EmailConexao::ServidorInformado conferiu, com o nome mantido para o TLS.
class EmailConexao::ServidorInformado::Imap < Net::IMAP
  def initialize(host, ip:, **)
    @ip_conferido = ip
    super(host, **)
  end

  private

  def tcp_socket(_host, port) = super(@ip_conferido, port)
end
