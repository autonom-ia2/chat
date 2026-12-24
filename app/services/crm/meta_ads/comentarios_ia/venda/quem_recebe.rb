# Vender na conversa (#4010): quem da equipe recebe um aviso da venda. É quem está com a conversa; sem ninguém nela, quem administra a
# conta. Sempre gente que vê a conversa e deixou aquele aviso ligado (Crm::MetaAdsSaleAlert).
#
# `alcanca?` diz se o aviso pode chegar a alguém agora: no navegador inscrito, ou no WhatsApp que a pessoa deixou, com um número da conta
# no ar (Crm::AvisoNoWhatsapp::Numeros). A inscrição do aplicativo (FCM) não conta, porque ninguém confirma que ela entrega. É o que deixa
# a atendente dizer "já chamei".
class Crm::MetaAds::ComentariosIa::Venda::QuemRecebe
  def self.aparelho?(user)
    VapidService.public_key.present? && user.notification_subscriptions.browser_push.any?(&:supported_browser_push_endpoint?)
  end

  # conversation: nil no Direct que parou e no Testar.
  def initialize(account:, conversation: nil)
    @account = account
    @conversation = conversation
  end

  # caso: 'wants', 'price' ou 'direct_stopped'.
  def pessoas(caso)
    fora = desligaram(caso)
    da_vez.reject { |user| fora.include?(user.id) }.select { |user| ve?(user) }
  end

  def alcanca?(caso)
    quem = pessoas(caso)
    quem.any? { |user| self.class.aparelho?(user) } || whatsapp?(quem)
  end

  # O primeiro nome, quando o aviso é de uma pessoa só.
  def nome(caso)
    quem = pessoas(caso)
    quem.first.available_name.to_s.split.first if quem.one?
  end

  private

  def da_vez
    @da_vez ||= @conversation&.assignee ? [@conversation.assignee] : @account.agents.where(account_users: { role: :administrator }).to_a
  end

  # Quem nunca mexeu não tem linha e recebe os três.
  def desligaram(caso)
    Crm::MetaAdsSaleAlert.where(account_id: @account.id, user_id: da_vez.map(&:id)).where(caso => false).pluck(:user_id)
  end

  def ve?(user)
    return true if @conversation.nil?

    account_user = AccountUser.find_by(account_id: @account.id, user_id: user.id)
    account_user.present? && ConversationPolicy.new({ user: user, account: @account, account_user: account_user }, @conversation).show?
  end

  def whatsapp?(quem)
    telefones = Crm::MetaAdsSaleAlert.where(account_id: @account.id, user_id: quem.map(&:id)).where.not(phone: nil).pluck(:phone)
    return false if telefones.empty?

    numeros = Crm::AvisoNoWhatsapp::Numeros.new(@account)
    telefones.any? { |telefone| numeros.alcanca?(telefone) }
  end
end
