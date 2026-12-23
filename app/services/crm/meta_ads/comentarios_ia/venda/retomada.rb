# Vender na conversa (#4010): a pessoa quis comprar, ou perguntou um preço que a atendente não sabe, e o prazo do Direct está acabando
# sem ela ter deixado o WhatsApp. Depois dele ninguém escreve mais para ela. A atendente pede o número uma vez, com as palavras dela.
#
# `cabe?` é conferido na varredura, na hora de tomar a vez e de novo na hora de postar. A vez (`asked_phone_again_at`) é tomada com a
# conversa travada: uma por conversa, mesmo com interesse em dois posts. Quem falhou antes de enviar devolve, e a próxima varredura
# tenta de novo enquanto houver prazo.
class Crm::MetaAds::ComentariosIa::Venda::Retomada
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  SALES = Crm::MetaAdsCommentSale
  # Desde a última vez em que ela escreveu ou tocou no botão. O prazo da Meta é de 24 h.
  DESDE = 22.hours
  ATE = 23.5.hours

  attr_reader :sale

  # As que esperam, das contas com a chave. A consulta segue o índice parcial idx_crm_meta_ads_comment_sales_no_phone.
  def self.pendentes
    contas = Account.public_send("feature_#{VENDA::FLAG}")
    SALES.joins(:conversation).where(account_id: contas.select(:id), phone: nil, asked_phone_again_at: nil, contacted_at: nil)
         .where('wants_at IS NOT NULL OR price_asked_at IS NOT NULL')
         .where(conversations: { last_activity_at: 24.hours.ago.. })
  end

  def initialize(sale)
    @sale = sale
  end

  def conversation
    @conversation ||= sale.conversation
  end

  # true quando ainda é a hora, e ninguém cuidou dela nem a bloqueou.
  def cabe?
    interesse? && !conversation.contact.blocked? && no_prazo? && !equipe_respondeu? && vendendo?
  end

  # O mesmo, com o que ela disse enquanto o modelo escrevia.
  def ainda_cabe?
    sale.reload
    cabe?
  end

  # O vínculo da atendente, com a vez tomada, ou nil.
  def tomar!
    conversation.with_lock do
      next unless sale.reload.asked_phone_again_at.nil? && !outra_resolveu? && cabe?

      agent_inbox = Autonomia::Agents::Operate.eligible_agent_inbox(conversation)
      sale.update!(asked_phone_again_at: Time.current) if agent_inbox
      agent_inbox
    end
  end

  def devolver!
    sale.update!(asked_phone_again_at: nil)
  end

  private

  def interesse?
    sale.phone.nil? && sale.contacted_at.nil? && sale.declined_at.nil? && (sale.wants_at || sale.price_asked_at).present?
  end

  # O outro post da mesma conversa já tem o número, ou já o pediu.
  def outra_resolveu?
    outras = SALES.where(conversation_id: sale.conversation_id).where.not(id: sale.id)
    outras.where.not(phone: nil).or(outras.where.not(asked_phone_again_at: nil)).exists?
  end

  def no_prazo?
    ultima = conversation.messages.incoming.reorder(:id).last
    aberta = Crm::MetaAds::ComentariosIa::JanelaDoToque.ultima_abertura(conversation, ultima)
    aberta.present? && aberta.between?(ATE.ago, DESDE.ago) && Conversations::MessageWindowService.new(conversation, automatic: true).can_reply?
  end

  def equipe_respondeu?
    desde = [sale.wants_at, sale.price_asked_at].compact.min
    conversation.assignee_id.present? || conversation.bot_handoff_waiting? ||
      conversation.messages.chat.outgoing.where(sender_type: 'User', created_at: desde..)
                  .any? { |message| Autonomia::Agents::Operate::PessoaDaEquipe.da_pessoa?(message) && !message.failed? }
  end

  def vendendo?
    care = VENDA::Ativa.na_conversa(conversation)
    (care ? [care] : VENDA::Ativa.no_direct(conversation)).any? { |um| um.id == sale.care_id }
  end
end
