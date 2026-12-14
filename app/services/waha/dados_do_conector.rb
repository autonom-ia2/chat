# #3325 — a resposta da caixa do WhatsApp API traz os dados do conector apenas para quem administra canais: o
# administrador ou a função com `integration_manage`, a mesma chave que já decide quem troca o `webhook_url`
# (Api::V1::Accounts::Concerns::InboxCredentialGuard). A caixa API que não é do conector não muda.
#
# Só o servidor grava a ligação da caixa com o conector: o Waha::InboxProvisioner (tela de criar caixa e convite) e a
# tarefa que atualiza as caixas antigas. Na API de caixas ela não é criada nem trocada, e o que faltar no envio continua
# como está gravado.
module Waha::DadosDoConector
  CHAVE = 'integration_manage'.freeze
  # Com eles, a trava de trazer conversas (Waha::Trazidas::LIBERADA): a API de caixas também não a liga nem a desliga.
  ATRIBUTOS = ['session', 'app_id', 'phone_numbers_app_id', 'account_token_owner_user_id', 'provisioning_pending',
               Waha::Trazidas::LIBERADA].freeze
  # O que liga a caixa ao conector. `provider` segue na resposta, porque só diz que a caixa é do WhatsApp API.
  LIGACAO = ['provider', *ATRIBUTOS].freeze

  # Gravados pelo servidor, cada um pela rota dele: a conexão por convite e a caixa de campanha.
  DO_SERVIDOR = %w[autonomia_invite_connection campaign_channel_type whatsapp_api_provider].freeze

  module_function

  def ve?(channel, account_user)
    return true unless channel.try(:waha_provider?)

    account_user.present? && account_user.permission_granted?(CHAVE)
  end

  def atributos(channel, account_user)
    return channel.try(:additional_attributes) if ve?(channel, account_user)

    channel.additional_attributes.except(*ATRIBUTOS)
  end

  # Os `additional_attributes` a gravar: os enviados, com o que é do servidor e não veio. Na caixa do conector, a ligação
  # gravada vale sempre.
  def completar(gravados, enviados)
    completos = enviados.reverse_merge(gravados.slice(*DO_SERVIDOR))
    do_conector?(gravados) ? completos.merge(gravados.slice(*LIGACAO)) : completos
  end

  # Mandar os mesmos valores de volta não é mudança, nem deixar de mandar.
  def muda_ligacao?(gravados, enviados)
    return true if enviados.key?('provider') && do_conector?(enviados) != do_conector?(gravados)

    ATRIBUTOS.any? { |chave| enviados.key?(chave) && enviados[chave].to_s != gravados[chave].to_s }
  end

  def do_conector?(atributos)
    atributos['provider'] == 'waha'
  end
end
