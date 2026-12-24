# Vender na conversa (#4010): pede à Meta o modelo com que o número oficial avisa a equipe (Crm::AvisoNoWhatsapp::Modelo). Roda quando
# alguém deixa o WhatsApp para ser avisado, quando o dono liga o Aviso de serviço (config/initializers/whatsapp_templates_consentimento_ligado.rb)
# e quando o modelo falta na hora de avisar (NoWhatsapp, com a caixa).
#
# Sem dizer a caixa, uma basta: a primeira do oficial que pode mandar. Sem a autorização do dono, o Garantir não cria nada. Repetir é seguro: ele não
# duplica pelo nome nem recria o que está em análise. Meta fora do ar: tenta de novo mais tarde.
class Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob < ApplicationJob
  class MetaFora < StandardError; end

  queue_as :low
  retry_on MetaFora, wait: 5.minutes, attempts: 3

  def perform(account_id, inbox_id = nil)
    account = Account.find_by(id: account_id)
    return unless Crm::MetaAds::ComentariosIa::Venda::Ativa.ligada?(account)
    return unless Crm::MetaAdsSaleAlert.where(account_id: account.id).where.not(phone: nil).exists?

    oficiais = Crm::AvisoNoWhatsapp::Numeros.new(account).oficiais
    inbox = inbox_id ? oficiais.find { |oficial| oficial.id == inbox_id } : oficiais.first
    pedir(inbox) if inbox
  end

  private

  def pedir(inbox)
    modelo = Whatsapp::Templates::Garantir.call(inbox: inbox, finalidade: Crm::AvisoNoWhatsapp::Modelo::FINALIDADE)
    Rails.logger.info("[aviso_no_whatsapp] modelo account=#{inbox.account_id} inbox=#{inbox.id} " \
                      "status=#{modelo[:status]} motivo=#{modelo[:motivo] || '-'}")
    raise MetaFora, "account=#{inbox.account_id} inbox=#{inbox.id}" if modelo[:motivo] == 'meta_fora'
  end
end
