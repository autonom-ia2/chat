# #3595: a pessoa gerou uma chave nova no perfil; as conexões do WhatsApp que usavam a antiga passam a usar a nova.
module ConexaoDoWhatsappSegueAChave
  extend ActiveSupport::Concern

  included do
    after_update_commit :renovar_conexoes_do_whatsapp, if: -> { saved_change_to_token? && owner_type == 'User' }
  end

  private

  def renovar_conexoes_do_whatsapp
    Waha::Conexoes::DonoDaChaveJob.perform_later('renovar', owner_id)
  end
end
