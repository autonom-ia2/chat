# Quem chega por uma porta de entrada do Direct (#4012): o link (e o QR Code) da caixa, reconhecido pelo código no `ref`.
#
# A Meta entrega o código em três lugares: num evento solto, quando quem já tinha conversa abre o link; e dentro da primeira
# mensagem ou do toque numa pergunta, quando a conversa é nova. O evento solto fica guardado por um dia: a próxima mensagem da
# pessoa ganha a marca da porta (MARCA), e é por ela que a boas-vindas sai (BoasVindas) e a chegada é contada.
#
# O link nunca vira toque de campanha: o anúncio é lido à parte, por Crm::MetaAds::MessagingReferral.
module Instagram::Portas::Chegada
  # No `additional_attributes` da mensagem da pessoa e no da boas-vindas: o id da Instagram::Porta.
  MARCA = 'instagram_porta_id'.freeze
  CLIQUE_VALE = 1.day

  module_function

  # Do evento solto. O clique fica guardado já: a mensagem da pessoa pode vir no mesmo lote, antes do job. O que a Meta
  # entrega com mais de um dia já não vale. Um erro aqui não pode parar os outros eventos do lote.
  def do_evento(messaging)
    pessoa = messaging.dig(:sender, :id).to_s
    hora = Crm::MetaAds::MessagingReferral::Click.time(messaging[:timestamp])
    return if hora && hora <= CLIQUE_VALE.ago

    caixas = Channel::Instagram.where(instagram_id: messaging.dig(:recipient, :id).to_s).filter_map(&:inbox)
    esquecer_cliques(caixas, pessoa) if de_anuncio?(messaging)
    porta = porta_do_codigo(caixas, codigo(messaging))
    clicou!(porta, pessoa, hora) if porta
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
  end

  def clicou!(porta, pessoa, hora)
    guardar_clique(porta, pessoa, hora)
    Instagram::Portas::AbriuOLinkJob.perform_later(porta.id, pessoa, hora&.to_i)
  end

  # Quem abriu o link com a conversa ainda aberta recebe já. Conversa encerrada ou pessoa que a caixa não conhece: vale na
  # próxima mensagem, que é onde a conversa continua.
  def abriu!(porta, pessoa, hora: Time.current)
    return if hora <= CLIQUE_VALE.ago

    conversation = conversa_aberta(porta.inbox, pessoa)
    return if conversation.nil?

    # A Meta reabre a janela de resposta de quem abre o link, a contar do clique.
    Crm::MetaAds::ComentariosIa::JanelaDoToque.anotar!(conversation, hora: hora)
    liberar_o_campo(conversation)
    Instagram::Portas::BoasVindas.new(porta, conversation).mandar!
  end

  # Só para as telas abertas, mesmo quando a boas-vindas não sai: não é mudança da conversa para webhook, robô ou automação.
  def liberar_o_campo(conversation)
    evento = Events::Base.new(Events::Types::CONVERSATION_UPDATED, Time.zone.now, conversation: conversation)
    ActionCableListener.instance.conversation_updated(evento)
  end

  # Os atributos com que a mensagem recebida nasce: a marca da porta, ou nada. O que a mensagem diz vale mais que o clique
  # guardado: quem abriu o link e só escreveu depois, por um anúncio, veio pelo anúncio. Um erro aqui não pode perder a mensagem.
  def marca_da_mensagem(inbox, messaging)
    return {} unless inbox.instagram_direct? && Instagram::Portas::Perguntas.ligada?(inbox.account)

    porta = Instagram::Porta.find_by(inbox_id: inbox.id, tipo: Instagram::Portas::Link::TIPO)
    return {} if porta.nil?

    veio_pelo_link?(porta, messaging) ? { MARCA => porta.id } : {}
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
    {}
  end

  # O clique é lido sempre: um vale uma mensagem.
  def veio_pelo_link?(porta, messaging)
    clicou = clique_guardado?(porta.inbox_id, messaging.dig(:sender, :id))
    codigo(messaging) == porta.codigo || (clicou && !de_anuncio?(messaging))
  end

  # O nosso código, venha de onde vier; nil quando não há.
  def codigo(messaging)
    referrals(messaging).pluck(:ref).find { |ref| ref.to_s.start_with?(Instagram::Porta::PREFIXO_DO_CODIGO) }
  end

  def de_anuncio?(messaging)
    referrals(messaging).any? { |referral| Crm::MetaAds::MessagingReferral.ad?(referral) }
  end

  def referrals(messaging)
    [messaging[:referral], messaging.dig(:message, :referral), messaging.dig(:postback, :referral)].grep(Hash).map(&:with_indifferent_access)
  end

  def porta_do_codigo(caixas, codigo)
    porta = codigo && Instagram::Porta.find_by(inbox_id: caixas.map(&:id), codigo: codigo.to_s)
    porta if porta && Instagram::Portas::Perguntas.ligada?(porta.account)
  end

  # Encerrada não vale nem na caixa de uma conversa só: ela reabre com a mensagem da pessoa, e não com o clique.
  def conversa_aberta(inbox, pessoa)
    contact_inbox = inbox.contact_inboxes.find_by(source_id: pessoa)
    conversation = contact_inbox && inbox.conversations.where(contact_inbox: contact_inbox).order(created_at: :desc).first
    conversation unless conversation.nil? || conversation.resolved?
  end

  # Um dia a contar do clique, e não da entrega. O valor é o id da porta.
  def guardar_clique(porta, pessoa, hora)
    resta = hora ? CLIQUE_VALE - (Time.current - hora) : CLIQUE_VALE
    Redis::Alfred.setex(chave(porta.inbox_id, pessoa), porta.id, resta.ceil.clamp(1, CLIQUE_VALE.to_i))
  end

  # Quem tocou num anúncio veio por ele: o clique de antes, no link, já não diz de onde a pessoa veio.
  def esquecer_cliques(caixas, pessoa)
    caixas.each { |inbox| Redis::Alfred.delete(chave(inbox.id, pessoa)) }
  end

  # Lê e apaga de uma vez: um clique vale uma mensagem. Sem Redis, a mensagem segue sem a marca.
  def clique_guardado?(inbox_id, pessoa)
    pessoa.present? && Redis::Alfred.delete(chave(inbox_id, pessoa)).to_i.positive?
  end

  def chave(inbox_id, pessoa)
    "instagram_portas:abriu:#{inbox_id}:#{pessoa}"
  end
end
