# #3793 — o `state` do login do Google e da Microsoft: assinado, vale 15 min e leva o que o retorno precisa saber, a
# conta, a caixa que está sendo reconectada, o e-mail que a pessoa digitou e se quem pediu pode trocar a credencial de
# uma caixa que já existe (integration_manage). O `state` antigo (sgid da conta) continua
# aceito no retorno, para quem estava no meio do login durante o deploy.
module EmailOauth::Estado
  PROPOSITO = 'email_oauth_state'.freeze
  VALIDADE = 15.minutes

  module_function

  def gerar(account:, inbox: nil, email: nil, return_to: nil, pode_trocar: false)
    dados = { 'account_id' => account.id, 'inbox_id' => inbox&.id, 'email' => email.presence, 'return_to' => return_to,
              'pode_trocar' => pode_trocar.presence }
    verificador.generate(dados.compact, expires_in: VALIDADE, purpose: PROPOSITO)
  end

  # nil quando o `state` não é deste formato (o sgid antigo, ou adulterado).
  def ler(token)
    verificador.verified(token.to_s, purpose: PROPOSITO)
  end

  def verificador
    Rails.application.message_verifier(PROPOSITO)
  end
end
