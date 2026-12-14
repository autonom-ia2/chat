require 'mail'

# #3836: o envio pela caixa (Mail::SMTP) no IP que o EmailConexao::ServidorInformado conferiu, com o nome mantido para o
# TLS, como o teste de conexão do cadastro. Registrado como `:smtp_da_caixa` (config/initializers/mailer.rb).
class EmailConexao::ServidorInformado::Entrega < Mail::SMTP
  private

  def build_smtp_session
    ip = EmailConexao::ServidorInformado.ip!(settings[:address])
    super.tap { |smtp| smtp.define_singleton_method(:tcp_socket) { |_address, port| super(ip, port) } }
  end
end
