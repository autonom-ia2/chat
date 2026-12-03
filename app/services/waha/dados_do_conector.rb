# #3325 — a resposta da caixa do WhatsApp API traz os dados do conector apenas para quem administra canais: o
# administrador ou a função com `integration_manage`, a mesma chave que já decide quem troca o `webhook_url`
# (Api::V1::Accounts::Concerns::InboxCredentialGuard). A caixa API que não é do conector não muda.
#
# Quem não recebe esses dados também não os apaga ao salvar: o que faltar no envio continua como está gravado.
module Waha::DadosDoConector
  CHAVE = 'integration_manage'.freeze
  ATRIBUTOS = %w[session app_id phone_numbers_app_id account_token_owner_user_id provisioning_pending].freeze
  # O que liga a caixa ao conector. `provider` segue na resposta, porque só diz que a caixa é do WhatsApp API.
  LIGACAO = ['provider', *ATRIBUTOS].freeze

  module_function

  def ve?(channel, account_user)
    return true unless channel.try(:waha_provider?)

    account_user.present? && account_user.permission_granted?(CHAVE)
  end

  def atributos(channel, account_user)
    return channel.try(:additional_attributes) if ve?(channel, account_user)

    channel.additional_attributes.except(*ATRIBUTOS)
  end

  # Os `additional_attributes` enviados, completados com a ligação gravada que não veio.
  def completar(channel, enviados)
    enviados.reverse_merge(channel.additional_attributes.slice(*LIGACAO))
  end

  def troca_ligacao?(channel, enviados)
    return false if enviados.nil? || !channel.try(:waha_provider?)

    LIGACAO.any? { |chave| enviados[chave].to_s != channel.additional_attributes[chave].to_s }
  end
end
