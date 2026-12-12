# #3793 — o `state` do login do Google e da Microsoft: assinado, vale 15 min e leva o que o retorno precisa saber, a
# conta, a caixa que está sendo reconectada, o e-mail que a pessoa digitou e se quem pediu pode trocar a credencial de
# uma caixa que já existe (integration_manage). O retorno só vale no navegador que pediu o login: o `state` leva um
# código que também fica num cookie desse navegador. Quem estava no meio do login com um pedido antigo entra de novo.
module EmailOauth::Estado
  PROPOSITO = 'email_oauth_state'.freeze
  VALIDADE = 15.minutes
  # Mesmo critério do cookie de sessão (config/initializers/session_store.rb).
  COOKIE_SEGURO = ActiveModel::Type::Boolean.new.cast(ENV.fetch('FORCE_SSL', false))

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

  # Guarda um código novo num cookie do navegador que pede o login e o devolve para ir no `state`. Um cookie por login:
  # duas abas abertas ao mesmo tempo não apagam o código uma da outra.
  def lembrar(cookies)
    codigo = SecureRandom.urlsafe_base64(24)
    cookies.encrypted[nome_do_cookie(codigo)] = { value: codigo, expires: VALIDADE.from_now, httponly: true, same_site: :lax,
                                                  secure: COOKIE_SEGURO }
    codigo
  end

  # O retorno veio do navegador que pediu o login: o cookie do código está nele. Cada código vale uma vez, marcado no
  # cache (no Redis, a marca é atômica: dois retornos com o mesmo código não passam os dois).
  def do_mesmo_navegador?(estado, cookies)
    codigo = estado['codigo'].to_s
    return false if codigo.blank?

    nome = nome_do_cookie(codigo)
    guardado = cookies.encrypted[nome].to_s
    cookies.delete(nome)
    ActiveSupport::SecurityUtils.secure_compare(guardado, codigo) && primeiro_uso?(codigo)
  end

  def primeiro_uso?(codigo)
    Rails.cache.write("email_oauth_usado:#{Digest::SHA256.hexdigest(codigo)}", true, expires_in: VALIDADE, unless_exist: true)
  end

  def nome_do_cookie(codigo)
    "email_oauth_#{Digest::SHA256.hexdigest(codigo).first(16)}"
  end

  def verificador
    Rails.application.message_verifier(PROPOSITO)
  end
end
