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
  SEM_PORTA = 0
  # Outro job gravando o clique da mesma pessoa ao mesmo tempo faz a gravação recomeçar.
  TENTATIVAS = 5

  module_function

  # Do evento solto. O clique fica guardado já: a mensagem da pessoa pode vir no mesmo lote, antes do job. O que a Meta
  # entrega com mais de um dia já não vale. Um erro aqui não pode parar os outros eventos do lote.
  def do_evento(messaging)
    pessoa = messaging.dig(:sender, :id).to_s
    hora = Crm::MetaAds::MessagingReferral::Click.time(messaging[:timestamp]) || Time.current
    return if hora <= CLIQUE_VALE.ago

    portas = portas_do_instagram(messaging.dig(:recipient, :id).to_s)
    return unless diz_de_onde?(messaging)

    porta = porta_do_codigo(portas, codigo(messaging))
    veio_por_outro_lugar(portas.where.not(inbox_id: porta&.inbox_id), pessoa, hora)
    clicou!(porta, pessoa, hora) if porta
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
  end

  # O clique que chega depois de um mais novo não manda nada: a pessoa já veio por outro lugar.
  def clicou!(porta, pessoa, hora)
    return unless guardar_clique(porta.inbox_id, pessoa, hora, porta.id)

    Instagram::Portas::AbriuOLinkJob.perform_later(porta.id, pessoa, hora.to_i)
  end

  # Quem abriu o link com a conversa ainda aberta recebe já. Conversa encerrada ou pessoa que a caixa não conhece: vale na
  # próxima mensagem, que é onde a conversa continua.
  def abriu!(porta, pessoa, hora: Time.current)
    return if hora <= CLIQUE_VALE.ago

    conversation = conversa_aberta(porta.inbox, pessoa)
    return if conversation.nil?

    # A Meta reabre a janela de resposta de quem abre o link, a contar do clique.
    Crm::MetaAds::ComentariosIa::JanelaDoToque.anotar!(conversation, hora: hora)
    liberar_o_campo(conversation.reload)
    # Entre o clique e este job, a pessoa pode ter tocado num anúncio ou já escrito: aí a boas-vindas não é mais daqui.
    return if passou?(Redis::Alfred.get(chave(porta.inbox_id, pessoa)), hora)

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

  # O clique é lido sempre: um vale uma mensagem. A que já diz de onde a pessoa veio, mesmo que por outra caixa deste Instagram,
  # deixa a hora: um clique de antes, entregue depois dela, não vale.
  def veio_pelo_link?(porta, messaging)
    clicou = clique_guardado(porta.inbox_id, messaging)
    return clicou.present? unless diz_de_onde?(messaging)

    gastar(porta.inbox_id, messaging, Crm::MetaAds::MessagingReferral::Click.time(messaging[:timestamp]) || Time.current)
    codigo(messaging) == porta.codigo
  end

  # Um anúncio ou um link com `ref`, o nosso ou o de outra ferramenta.
  def diz_de_onde?(messaging)
    de_anuncio?(messaging) || referrals(messaging).any? { |referral| referral[:ref].present? }
  end

  # O nosso código, venha de onde vier; nil quando não há. Num anúncio não vale: a pessoa veio pelo anúncio.
  def codigo(messaging)
    return if de_anuncio?(messaging)

    referrals(messaging).pluck(:ref).find { |ref| ref.to_s.start_with?(Instagram::Porta::PREFIXO_DO_CODIGO) }
  end

  def de_anuncio?(messaging)
    referrals(messaging).any? { |referral| Crm::MetaAds::MessagingReferral.ad?(referral) }
  end

  def referrals(messaging)
    [messaging[:referral], messaging.dig(:message, :referral), messaging.dig(:postback, :referral)].grep(Hash).map(&:with_indifferent_access)
  end

  # Sem nenhuma porta neste Instagram, o clique num anúncio custa só esta consulta.
  def portas_do_instagram(instagram_id)
    canais = Channel::Instagram.where(instagram_id: instagram_id).select(:id)
    Instagram::Porta.where(inbox_id: Inbox.where(channel_type: 'Channel::Instagram', channel_id: canais).select(:id))
  end

  def porta_do_codigo(portas, codigo)
    porta = codigo && portas.find_by(codigo: codigo.to_s)
    porta if porta && Instagram::Portas::Perguntas.ligada?(porta.account)
  end

  # Encerrada não vale nem na caixa de uma conversa só: ela reabre com a mensagem da pessoa, e não com o clique.
  def conversa_aberta(inbox, pessoa)
    contact_inbox = inbox.contact_inboxes.find_by(source_id: pessoa)
    conversation = contact_inbox && inbox.conversations.where(contact_inbox: contact_inbox).order(created_at: :desc).first
    conversation unless conversation.nil? || conversation.resolved?
  end

  # Um dia a contar do clique, e não da entrega. O valor: o id da porta e a hora do clique. A Meta não garante a ordem: o que
  # chega atrasado não troca o mais novo, e o entregue duas vezes não volta a valer depois de gasto: a resposta é nil. Compara e
  # grava numa transação (WATCH/MULTI): se outro job gravou no meio, compara de novo.
  def guardar_clique(inbox_id, pessoa, hora, porta_id)
    chave = chave(inbox_id, pessoa)
    resta = (CLIQUE_VALE - (Time.current - hora)).ceil.clamp(1, CLIQUE_VALE.to_i)
    Redis::Alfred.with do |redis|
      TENTATIVAS.times do
        gravou = redis.watch(chave) do
          next redis.unwatch && :passou if passou?(redis.get(chave), hora)

          redis.multi { |transacao| transacao.set(chave, "#{porta_id}:#{hora.to_i}", ex: resta) }
        end
        return (true unless gravou == :passou) if gravou
      end
    end
    nil
  end

  # O clique desta hora já não vale: há um mais novo, ou ele mesmo já foi gasto.
  def passou?(guardado, hora)
    porta_id, clicado_em = guardado.to_s.split(':').map(&:to_i)
    return false if clicado_em.nil?

    clicado_em > hora.to_i || (clicado_em == hora.to_i && porta_id == SEM_PORTA)
  end

  # Quem tocou num anúncio, ou abriu o link de outra caixa deste Instagram, veio por ali: o clique de antes, no link daqui, já
  # não diz de onde a pessoa veio. Fica a hora, sem porta nenhuma, para o link aberto antes e entregue depois também não valer.
  # Só onde há link e a conta usa as portas.
  def veio_por_outro_lugar(portas, pessoa, hora)
    caixas = Inbox.where(id: portas.where(tipo: Instagram::Portas::Link::TIPO).select(:inbox_id))
    caixas.includes(:account).find_each do |inbox|
      guardar_clique(inbox.id, pessoa, hora, SEM_PORTA) if Instagram::Portas::Perguntas.ligada?(inbox.account)
    end
  end

  # O id da porta clicada antes desta mensagem. Um clique vale uma mensagem, e só sai daqui com ela gravada: a que falhou volta
  # e ainda o encontra. Gasto, fica a hora, para um clique mais velho entregue depois não valer. A mensagem de antes do clique,
  # entregue atrasada, não o gasta. Sem Redis, segue sem a marca.
  def clique_guardado(inbox_id, messaging)
    porta_id, clicado_em = Redis::Alfred.get(chave(inbox_id, messaging.dig(:sender, :id))).to_s.split(':').map(&:to_i)
    return if porta_id.nil? || porta_id == SEM_PORTA

    escrita_em = Crm::MetaAds::MessagingReferral::Click.time(messaging[:timestamp])
    return if escrita_em && escrita_em.to_i < clicado_em

    gastar(inbox_id, messaging, Time.zone.at(clicado_em))
    porta_id
  end

  # Roda depois de a mensagem estar gravada: sem Redis, o clique fica, e o resto do que se faz com a mensagem segue.
  def gastar(inbox_id, messaging, hora)
    ActiveRecord.after_all_transactions_commit do
      guardar_clique(inbox_id, messaging.dig(:sender, :id), hora, SEM_PORTA)
    rescue StandardError => e
      ChatwootExceptionTracker.new(e).capture_exception
    end
  end

  def chave(inbox_id, pessoa)
    "instagram_portas:abriu:#{inbox_id}:#{pessoa}"
  end
end
