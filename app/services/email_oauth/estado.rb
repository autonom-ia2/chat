# #3793 — o `state` do login do Google e da Microsoft: assinado, vale 15 min e leva o que o retorno precisa saber, a
# conta, a caixa que está sendo reconectada, o e-mail que a pessoa digitou e se quem pediu pode trocar a credencial de
# uma caixa que já existe (integration_manage). O retorno só vale no navegador que pediu o login: o `state` leva um
# código que também fica na sessão desse navegador. Quem estava no meio do login com um pedido antigo entra de novo.
module EmailOauth::Estado
  PROPOSITO = 'email_oauth_state'.freeze
  VALIDADE = 15.minutes
  CHAVE_DA_SESSAO = :email_oauth_codigos
  # Logins abertos ao mesmo tempo no mesmo navegador (abas).
  CODIGOS_GUARDADOS = 5

  module_function

  # Opções: email, return_to, pode_trocar e codigo (o de `lembrar`).
  def gerar(account:, inbox: nil, **opcoes)
    dados = { 'account_id' => account.id, 'inbox_id' => inbox&.id, 'email' => opcoes[:email].presence,
              'return_to' => opcoes[:return_to], 'pode_trocar' => opcoes[:pode_trocar].presence, 'codigo' => opcoes[:codigo] }
    verificador.generate(dados.compact, expires_in: VALIDADE, purpose: PROPOSITO)
  end

  # nil quando o `state` não é deste formato (o sgid antigo, ou adulterado).
  def ler(token)
    verificador.verified(token.to_s, purpose: PROPOSITO)
  end

  # Guarda um código novo na sessão do navegador que pede o login e o devolve para ir no `state`.
  def lembrar(session)
    codigo = SecureRandom.urlsafe_base64(24)
    session[CHAVE_DA_SESSAO] = (Array(session[CHAVE_DA_SESSAO]) + [codigo]).last(CODIGOS_GUARDADOS)
    codigo
  end

  # O retorno veio do navegador que pediu o login: o código do `state` está na sessão. Cada código vale uma vez.
  def do_mesmo_navegador?(estado, session)
    codigo = estado['codigo'].to_s
    guardados = Array(session[CHAVE_DA_SESSAO])
    achado = codigo.present? && guardados.any? { |guardado| ActiveSupport::SecurityUtils.secure_compare(guardado.to_s, codigo) }
    session[CHAVE_DA_SESSAO] = guardados - [codigo] if achado
    achado
  end

  def verificador
    Rails.application.message_verifier(PROPOSITO)
  end
end
