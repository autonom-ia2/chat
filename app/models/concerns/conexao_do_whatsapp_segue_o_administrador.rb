# #3595: quem deixa de ser administrador da conta, ou sai dela, não leva junto as conexões do WhatsApp que usam a chave dela.
#
# A marca é posta a cada gravação, dentro da transação: o Enterprise grava o papel e a função personalizada em dois `update!`
# seguidos, e no commit o `saved_change_to_role?` já é o da segunda. Quem decide se a conexão muda é o job, que olha se a pessoa
# ainda é administradora quando ele roda.
module ConexaoDoWhatsappSegueOAdministrador
  extend ActiveSupport::Concern

  included do
    after_update :marcar_mudanca_de_papel, if: :saved_change_to_role?
    after_commit :conferir_conexoes_do_whatsapp, on: :update, if: :mudou_de_papel?
    after_commit :passar_conexoes_do_whatsapp, on: :destroy, unless: :integration?
  end

  private

  def marcar_mudanca_de_papel
    @mudou_de_papel = true
  end

  def mudou_de_papel?
    @mudou_de_papel && !integration?
  end

  def conferir_conexoes_do_whatsapp
    @mudou_de_papel = false
    passar_conexoes_do_whatsapp
  end

  def passar_conexoes_do_whatsapp
    Waha::Conexoes::DonoDaChaveJob.perform_later('passar', user_id, account_id: account_id, quem_pediu_id: Current.user&.id)
  end
end
