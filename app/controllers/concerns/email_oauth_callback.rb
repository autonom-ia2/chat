# #3793 — o retorno do login do e-mail (Google e Microsoft): o `state` novo, a caixa reconectada, as conferências antes
# de gravar e os motivos de falha que a tela sabe explicar.
module EmailOauthCallback
  extend ActiveSupport::Concern

  private

  def falha_no_retorno(error)
    case error
    when OAuth2::Error
      return falha_desconhecida(error) unless %w[google microsoft].include?(provider_name)

      # A troca do código falhou com um motivo que a tela explica (segredo errado, endereço de retorno, código vencido).
      Rails.logger.error("[OauthCallback] #{provider_name} token exchange: #{error.code} #{sanitize_for_log(error.description)}")
      redirect_to error_redirect_path(codigo_da_troca(error))
    when ActiveRecord::RecordInvalid
      return redirect_to error_redirect_path('email_ja_conectado') if email_de_outra_conta?(error)

      falha_desconhecida(error)
    else
      falha_desconhecida(error)
    end
  end

  def falha_desconhecida(error)
    ChatwootExceptionTracker.new(error).capture_exception
    Rails.logger.error("[OauthCallback] #{provider_name} failed: #{error.class}: #{sanitize_for_log(error.message)}")
    redirect_to error_redirect_path('token_exchange_failed')
  end

  # O e-mail já é uma caixa de outra conta da plataforma.
  def email_de_outra_conta?(error)
    error.record.is_a?(Channel::Email) && error.record.errors.of_kind?(:email, :taken)
  end

  # #3793: o administrador da Microsoft aprovou o app pelo link de consentimento. Não há código para trocar: a pessoa
  # volta à tela do canal para entrar com a conta da caixa.
  def admin_consent_sem_codigo?
    params[:admin_consent].present? && oauth_code.blank? && params[:error].blank?
  end

  def handle_admin_consent
    acct = conta_ou_nada
    redirect_to(acct ? "/app/accounts/#{acct.id}/settings/inboxes/new?oauth_aviso=admin_consent" : '/')
  end

  def codigo_da_troca(error)
    aadsts = error.description.to_s.split.find { |parte| parte.start_with?('AADSTS') }
    aadsts&.delete_suffix(':').presence || error.code.presence || 'token_exchange_failed'
  end

  # #3793: a reconexão diz no `state` qual caixa é; o retorno não adivinha pelo e-mail do login.
  def canal_reconectado
    return if estado['inbox_id'].blank?

    @canal_reconectado ||= account.inboxes.find_by(id: estado['inbox_id'])&.channel.then { |canal| canal if canal.is_a?(Channel::Email) }
  end

  def motivo_para_nao_gravar
    # A caixa da reconexão sumiu no meio do login: o login era para ela, não para outra caixa com o mesmo e-mail.
    return 'caixa_nao_existe' if estado['inbox_id'].present? && canal_reconectado.blank?
    return 'conta_diferente' if conta_diferente?
    return 'gmail_sem_permissao' unless permissao_do_email_concedida?

    'sem_permissao_para_trocar' if troca_sem_permissao?
  end

  # #3793: quem entrou no provedor não é o e-mail esperado. Na reconexão, só as identidades da caixa gravada contam (o
  # e-mail do pedido não pode ampliar o que a caixa aceita); no resto, o e-mail digitado. Gravar seria ler e responder
  # pela caixa errada. Sem nada esperado (onboarding, pedido antigo), não há o que conferir.
  def conta_diferente?
    esperados = (canal_reconectado ? [canal_reconectado.email, canal_reconectado.imap_login] : [estado['email']])
    esperados = esperados.compact_blank.map(&:downcase)
    return false if esperados.empty?

    identidades = [users_data['email'], users_data['preferred_username'], users_data['upn']].compact_blank.map(&:downcase)
    esperados.intersect?(identidades).!
  end

  # #3793: trocar a credencial de uma caixa que já existe pede integration_manage, também quando a caixa é achada pelo
  # e-mail do login (sem inbox_id no pedido).
  def troca_sem_permissao?
    return false if estado.blank? || estado['pode_trocar'].present?

    (canal_reconectado || find_channel_by_email).present?
  end

  # #3793: quem não pode trocar a entrada volta com a caixa do e-mail, para ver se ela está recebendo.
  def caixa_do_motivo(motivo)
    return unless motivo == 'sem_permissao_para_trocar'

    (canal_reconectado || find_channel_by_email)&.inbox&.id
  end

  # Só o Google deixa desmarcar a permissão do e-mail na tela de consentimento.
  def permissao_do_email_concedida?
    true
  end

  # O retorno do Google e da Microsoft só vale no navegador que pediu o login. Os outros provedores seguem como antes.
  def retorno_valido?
    return true unless %w[google microsoft].include?(provider_name)

    ::EmailOauth::Estado.do_mesmo_navegador?(estado, cookies)
  end

  def estado
    @estado ||= ::EmailOauth::Estado.ler(params[:state]) || {}
  end

  def conta_ou_nada
    account
  rescue StandardError
    nil
  end
end
