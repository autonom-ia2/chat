# #3794 — o que uma falha ao ler a caixa de e-mail quer dizer.
# - :passageira: o provedor está fora ou pediu para esperar (5xx, 429, temporarily_unavailable). Não conta como queda.
# - motivo (String): a conexão não volta sozinha; a caixa é marcada na hora, com o motivo que a tela usa para dizer o
#   que fazer. `chave_recusada`: o ID ou o segredo do app (o do Google Cloud ou do Azure da empresa) foi recusado, por
#   exemplo o segredo da Microsoft venceu (AADSTS7000222) ou o app foi apagado; entrar de novo não resolve, é preciso
#   trocar a chave. `acesso_revogado`: o login da caixa perdeu a validade (senha trocada, acesso removido); entrar de novo
#   resolve. `login_recusado`: o servidor de e-mail recusou o login com um código de resposta de autenticação (RFC 5530).
#   `servidor_recusado` (#3836): o endereço informado caiu na rede interna, na leitura ou no envio; trocar o endereço resolve.
# - nil: falha que não se sabe classificar; conta no contador, como antes (Reauthorizable).
module Imap::QuedaDaConexao
  MOTIVO_DO_OAUTH = {
    'invalid_client' => 'chave_recusada',
    'unauthorized_client' => 'chave_recusada',
    'deleted_client' => 'chave_recusada',
    'invalid_grant' => 'acesso_revogado'
  }.freeze
  PASSAGEIRAS_DO_OAUTH = %w[temporarily_unavailable server_error].freeze
  # RFC 5530: UNAVAILABLE e afins são temporários e ficam de fora.
  RECUSAS_DO_IMAP = %w[AUTHENTICATIONFAILED AUTHORIZATIONFAILED EXPIRED].freeze

  module_function

  def do_oauth(error)
    status = error.response.try(:status).to_i
    codigo = error.code.to_s
    return :passageira if status >= 500 || status == 429 || PASSAGEIRAS_DO_OAUTH.include?(codigo)

    MOTIVO_DO_OAUTH[codigo]
  end

  def do_login(error)
    codigo = error.response&.data.try(:code)&.name.to_s.upcase
    'login_recusado' if RECUSAS_DO_IMAP.include?(codigo)
  end
end
