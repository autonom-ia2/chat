# Vender na conversa (#4010): quem espera uma pessoa da equipe no Direct. É a mesma régua no alto do post (`care`) e na faixa de Seus posts, que
# mostra as pessoas de todos os posts da conta. Quem olha vê só as conversas que já veria.
#
# Uma linha por conversa: quem quer comprar (`wants`), quem perguntou um preço que a atendente não sabe (`price`) e quem ficou sem resposta
# (`no_answer`, anotado pelo SemRespostaJob). Quem quis comprar um produto com link já o recebeu, e só espera se deixou o WhatsApp.
#
# Sai daqui quem a equipe respondeu depois (pelo painel ou pelo aplicativo do Instagram), quem foi chamado no WhatsApp (`contacted_at`), quem
# disse não, a conversa resolvida, o contato bloqueado e, passados 7 dias, quem não deixou o número. Quem ficou sem resposta sai também quando
# a atendente responde. Abrir a conversa ou parar de vender não tira ninguém.
class Crm::MetaAds::ComentariosIa::Venda::Esperando
  SALES = Crm::MetaAdsCommentSale
  JANELA = Crm::MetaAds::ComentariosIa::Cuidar::JANELA
  LINK = Crm::MetaAds::ComentariosIa::Venda::LerOTexto::LINK
  ORDEM = %w[wants price no_answer].freeze
  # Em `additional_attributes` da conversa: { 'message_id', 'at' } da mensagem que ficou sem resposta. Só ids e hora.
  SEM_RESPOSTA = 'venda_sem_resposta'.freeze
  # Quantas pessoas a tela recebe. Passou disso, as mais antigas de cada motivo ficam para quando as da frente saírem.
  LIMITE = 50

  Linha = Struct.new(:conversation, :sale, :kind, :message, :at, keyword_init: true)

  # Sem callbacks e só a chave: não é mudança da conversa para webhook, robô ou automação, nem apaga o que outro job gravou junto.
  def self.anotar!(message)
    anotacao = { SEM_RESPOSTA => { 'message_id' => message.id, 'at' => message.created_at.to_i } }
    Conversation.where(id: message.conversation_id).update_all( # rubocop:disable Rails/SkipsModelValidations
      ["additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) || ?::jsonb", anotacao.to_json]
    )
  end

  # account_user: quem olha. care: só as pessoas deste cuidado.
  def initialize(account_user:, care: nil)
    @account = account_user.account
    @account_user = account_user
    @care = care
  end

  # Quem esperou mais aparece primeiro, dentro do mesmo motivo.
  def call
    linhas = sem_quem_a_equipe_respondeu(das_vendas + sem_resposta)
    linhas = linhas.sort_by { |linha| [ORDEM.index(linha.kind), linha.at] }.uniq { |linha| linha.conversation.id }.first(LIMITE)
    linhas.map { |linha| na_tela(linha) }
  end

  # Quantas pessoas quiseram comprar neste cuidado, das conversas que quem olha vê.
  def quiseram_comprar
    self.class.que_quiseram(@account, @care.id).where(conversation_id: vistas.select(:id)).count
  end

  def self.que_quiseram(account, care_id)
    SALES.where(account_id: account.id, care_id: care_id).where.not(wants_at: nil)
  end

  private

  def das_vendas
    esperam = SALES.where(account_id: @account.id, contacted_at: nil, declined_at: nil, conversation_id: em_aberto.select(:id))
                   .where('phone IS NOT NULL OR wants_at >= :desde OR price_asked_at >= :desde', desde: JANELA.ago)
    esperam = esperam.where(care_id: @care.id) if @care
    esperam.includes(:care, :wants_message, :price_message, conversation: [:contact, :inbox]).filter_map { |sale| da_venda(sale) }
  end

  def da_venda(sale)
    if sale.wants_at && (sale.phone || !com_link?(sale.care))
      Linha.new(conversation: sale.conversation, sale: sale, kind: 'wants', message: sale.wants_message, at: sale.wants_at)
    elsif sale.price_asked_at
      Linha.new(conversation: sale.conversation, sale: sale, kind: 'price', message: sale.price_message, at: sale.price_asked_at)
    end
  end

  def com_link?(care)
    care.sells_excerpts.any? { |trecho| trecho['kind'] == LINK }
  end

  def sem_resposta
    anotadas = em_aberto.where(last_activity_at: JANELA.ago..).where('conversations.additional_attributes -> ? IS NOT NULL', SEM_RESPOSTA)
    anotadas = anotadas.where(Crm::MetaAds::ComentariosIa::Painel::CARE_ID.eq(@care.id.to_s)) if @care
    linhas = anotadas.includes(:contact, :inbox).filter_map { |conversation| da_anotacao(conversation) }
    respondidas = respondidas_pela_atendente(linhas)
    linhas.reject { |linha| respondidas.include?(linha.conversation.id) }
  end

  def da_anotacao(conversation)
    anotacao = conversation.additional_attributes[SEM_RESPOSTA]
    at = Time.zone.at(anotacao['at'].to_i)
    message = conversation.messages.incoming.find_by(id: anotacao['message_id']) if at > JANELA.ago
    Linha.new(conversation: conversation, kind: 'no_answer', message: message, at: at) if message
  end

  def respondidas_pela_atendente(linhas)
    desde = linhas.to_h { |linha| [linha.conversation.id, linha.message.id] }
    Message.unscope(:order).where(conversation_id: desde.keys, message_type: :outgoing, private: false, sender_type: 'AgentBot')
           .where.not(status: :failed).group(:conversation_id).maximum(:id).select { |id, ultima| ultima > desde.fetch(id) }.keys
  end

  def sem_quem_a_equipe_respondeu(linhas)
    return [] if linhas.empty?

    desde = linhas.map(&:at).min
    ultimas = Crm::MetaAds::ComentariosIa::UltimaDaEquipe.por_conversa(
      Message.where(conversation_id: linhas.map { |linha| linha.conversation.id }, created_at: desde..)
    )
    linhas.reject { |linha| ultimas[linha.conversation.id]&.after?(linha.at) }
  end

  def em_aberto
    vistas.where.not(status: :resolved).where(contact_id: @account.contacts.where(blocked: false).select(:id))
  end

  def vistas
    @vistas ||= Conversations::PermissionFilterService.new(@account.conversations, @account_user.user, @account, for_reading: true)
                                                      .perform.unscope(:order)
  end

  # `sale_id`: a linha que "Chamar no WhatsApp" marca. `comment`: de onde a pessoa veio, para responder ali quando o Direct fechou
  # (`perfil` é o do post, em Seus posts).
  def na_tela(linha)
    conversation = linha.conversation
    { id: conversation.display_id, sale_id: linha.sale&.id, kind: linha.kind, name: conversation.contact.name.presence,
      said: linha.message&.content.presence, at: linha.at.iso8601, phone: linha.sale&.phone, best_time: linha.sale&.best_time,
      direct_open: escreve?(conversation) && Conversations::MessageWindowService.new(conversation, automatic: true).can_reply?,
      conversation_path: "/app/accounts/#{@account.id}/conversations/#{conversation.display_id}", comment: comentario(conversation) }
  end

  def escreve?(conversation)
    @quem_abre ||= { user: @account_user.user, account: @account, account_user: @account_user }
    Pundit.policy!(@quem_abre, conversation).show?
  end

  def comentario(conversation)
    comment = conversation.additional_attributes.to_h['meta_ads_comment']
    comment&.slice('network', 'comment_id', 'post_id', 'ad_id')&.merge('perfil' => SeusPosts::Perfil.id_do(conversation.inbox.channel))
  end
end
