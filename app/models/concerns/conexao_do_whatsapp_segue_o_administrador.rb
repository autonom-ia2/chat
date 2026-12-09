# #3595: quem deixa de ser administrador da conta, ou sai dela, não leva junto as conexões do WhatsApp que usam a chave dela.
module ConexaoDoWhatsappSegueOAdministrador
  extend ActiveSupport::Concern

  included do
    after_update_commit :passar_conexoes_do_whatsapp, if: :deixou_de_ser_administrador?, unless: :integration?
    after_destroy_commit :passar_conexoes_do_whatsapp, unless: :integration?
  end

  private

  def deixou_de_ser_administrador?
    saved_change_to_role? && role_before_last_save == 'administrator'
  end

  def passar_conexoes_do_whatsapp
    Waha::Conexoes::DonoDaChaveJob.perform_later('passar', user_id, account_id: account_id, quem_pediu_id: Current.user&.id)
  end
end
