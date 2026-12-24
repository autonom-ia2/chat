# Vender na conversa (#4010): a régua única. A tela pergunta se mostra "O que você vende?"; o turno, qual cuidado está vendendo
# nesta conversa.
#
# Vale com a chave da conta, os Agentes ligados, a chave de IA da própria conta (ChaveDaConta), o cuidado ligado e vendendo, e uma
# atendente nossa respondendo aquele Direct. Com a chave da conta desligada, sai na primeira conferência, sem ir ao banco.
module Crm::MetaAds::ComentariosIa::Venda::Ativa
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  module_function

  def ligada?(account)
    return false unless account&.feature_enabled?(VENDA::FLAG)

    Autonomia::Agents::Config.enabled?(account) && Crm::MetaAds::ComentariosIa::ChaveDaConta.de(account).present?
  end

  # inbox: a caixa do Instagram do post ou anúncio (nil sem ela). Quem muda o cuidado é conferido pelo controller do alvo.
  def pode_oferecer_a_venda?(inbox:, account_user:)
    return false unless inbox&.instagram_direct? && ligada?(inbox.account)
    return false unless Autonomia::Agents::CaixaAlcancavel.new(account_user: account_user).alcanca?(inbox)

    entrada = Crm::MetaAds::ComentariosIa::Venda::ComoEntra.new(inbox).entrada
    entrada.present? && (entrada.usa? || account_user.permission_granted?('autonomia_manage'))
  end

  # O cuidado do post de onde a pessoa veio, se ele está vendendo aqui. nil também para quem escreveu direto (Contexto) e para a
  # conversa que nasceu de uma reclamação. Sem conseguir ler, o turno segue como se não houvesse venda.
  def na_conversa(conversation)
    return unless conversation.account.feature_enabled?(VENDA::FLAG)

    care = care_do_privado(conversation)
    care if care && ligada?(conversation.account) && atendente_responde?(conversation)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    nil
  end

  # O que se vende na caixa de quem escreveu direto, do que começou por último para o mais antigo. Vazio também para a conversa que
  # nasceu de uma reclamação ou de um privado recusado: essa é da equipe.
  def no_direct(conversation)
    return [] unless conversation.account.feature_enabled?(VENDA::FLAG) && conversation.inbox.instagram_direct?

    return [] if da_equipe?(conversation) || !ligada?(conversation.account) || !atendente_responde?(conversation)

    vendendo(conversation.inbox).order(selling_since: :desc, id: :desc).to_a
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    []
  end

  # Os cuidados que vendem nesta caixa.
  def vendendo(inbox)
    Crm::MetaAdsCommentCare.vendendo.where(account_id: inbox.account_id, inbox_id: inbox.id)
  end

  # Um post vende nesta caixa, e ninguém nosso responde o Direct.
  def direct_parado?(inbox)
    return false unless inbox.instagram_direct? && ligada?(inbox.account) && vendendo(inbox).exists?

    agente = Autonomia::Agents::QuemResponde.porta_da_caixa(inbox)&.agent
    agente.nil? || Crm::MetaAds::ComentariosIa::Porta.motivo_do(agente).present?
  end

  # A atendente que a venda criou, quando não há mais nada para ela dizer: nenhum post vende nesta caixa, e ela segue com a
  # instrução de nascença e sem material. Nunca é verdade para um agente que já era da conta. A chave desligada conta como
  # "nenhum post vende": desligar a chave não pode deixar ninguém falando sozinho.
  def sem_nada_a_dizer?(agent, inbox)
    marca = agent&.config.to_h[VENDA::MARCA]
    return false if marca.blank? || marca != VENDA.impressao(agent.instruction) || agent.accepted_sources.exists?

    !(ligada?(inbox.account) && vendendo(inbox).exists?)
  end

  # A pessoa quer comprar, ou perguntou um preço, e a atendente segue com ela: a leitura da IA do CRM ("já chamei a equipe") não tira a
  # conversa no meio da venda (Crm::Ai::HandoffExecutor). Quem reclamou ou pediu uma pessoa depois disso passa como sempre: o aviso da
  # atendente é mais novo, ou ela mesma já passou a conversa. O interesse antigo (Registrar::VOLTA) não segura mais ninguém.
  def segura?(conversation)
    return false if conversation.bot_handoff_waiting?

    care = na_conversa(conversation)
    cares = care ? [care] : no_direct(conversation)
    return false if cares.empty?

    desde = ultimo_interesse(conversation, cares)
    return false unless desde&.after?(VENDA::Registrar::VOLTA.ago)

    agente = Autonomia::Agents::QuemResponde.agent_inbox(conversation)&.agent
    !Autonomia::Agents::AgenteSoInforma.avisou?(conversation, agente, desde: desde)
  end

  def ultimo_interesse(conversation, cares)
    Crm::MetaAdsCommentSale.where(conversation_id: conversation.id, care_id: cares.map(&:id), contacted_at: nil)
                           .pluck(:wants_at, :price_asked_at).flatten.compact.max
  end
  private_class_method :ultimo_interesse

  # A conversa que nasceu de um comentário sem o privado.
  def da_equipe?(conversation)
    origem = conversation.additional_attributes.to_h['meta_ads_comment']
    origem.is_a?(Hash) && origem['private_reply'] != true
  end

  def care_do_privado(conversation)
    origem = conversation.additional_attributes.to_h['meta_ads_comment']
    return unless origem.is_a?(Hash) && origem['private_reply'] == true

    vendendo(conversation.inbox).find_by(id: origem['care_id'])
  end
  private_class_method :care_do_privado

  def atendente_responde?(conversation)
    agente = Autonomia::Agents::QuemResponde.agent_inbox(conversation)&.agent
    agente.present? && Crm::MetaAds::ComentariosIa::Porta.motivo_do(agente).nil?
  end
  private_class_method :atendente_responde?
end
