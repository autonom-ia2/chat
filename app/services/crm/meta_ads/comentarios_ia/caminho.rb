# Cuidar dos comentários (#3306), "só para quem segue": o que a IA manda no Direct em cada ponto do caminho.
#
# 1. `abrir!`: o primeiro privado, com o botão ("Quero receber"). O caminho (Crm::MetaAdsCommentPath) nasce antes do envio,
#    porque o botão leva o id dele, assinado; se a Meta recusar, ele sai.
# 2. `perguntar!`: quem tocou e não segue recebe o pedido para seguir, com o botão "Já sigo". Tocou de novo sem seguir:
#    "ainda não vi você entre os seguidores", com o botão outra vez, quantas vezes for.
# 3. `entregar!`: quem segue recebe o arquivo e a mensagem do dono, com o link. O que já saiu não sai de novo.
#
# A saída segura: a Meta recusou o botão, e o mesmo texto vai sem ele, pedindo que a pessoa responda. Qualquer resposta vale
# como o toque (Toque.resposta!).
#
# O arquivo só vai depois do toque ou da resposta, que abrem a janela da Meta: foto, vídeo e áudio aparecem na conversa,
# até um tamanho; os outros, e o que a Meta recusar, vão num botão que abre o arquivo. PDF e documento vão sempre no botão
# (#3480): o anexo `file` abre atrás do aviso "link fora do Facebook" (cdn.fbsbx.com) e a mensagem do dono fala em "Abrir o
# arquivo", um botão que só existe quando o arquivo vai por ele.
#
# Cada mensagem fica na conversa com o id da Meta (source_id) e a marca de envio automático, como o primeiro privado.
class Crm::MetaAds::ComentariosIa::Caminho
  # A Meta não aceitou a entrega, ou não respondeu: quem toca vê a conversa passar para a equipe.
  class NaoSaiu < StandardError; end

  MENSAGEM = Crm::MetaAds::ComentariosIa::Mensagem
  TERMINOU = { working_at: nil, sending_at: nil }.freeze
  # A Meta baixa o arquivo durante a chamada.
  PRAZO_DO_ARQUIVO = 30
  # Como a Meta mostra cada tipo dentro da conversa, e até que tamanho. Igual à tela (comentariosIa/caminhoDoPrivado.js).
  NA_CONVERSA = {
    'image' => [8.megabytes, %w[image/png image/jpeg]],
    'video' => [25.megabytes, %w[video/mp4 video/ogg video/quicktime video/webm]],
    'audio' => [25.megabytes, %w[audio/aac audio/mp4 audio/x-m4a audio/wav]]
  }.freeze

  # Devolve um resultado como o do InstagramPrivateReply. O Error dele sobe, depois de o caminho que não saiu ser apagado.
  def self.abrir!(care:, inbox:, comentario_id:, &envio)
    path = Crm::MetaAdsCommentPath.find_or_create_by!(account_id: care.account_id, comment_id: comentario_id.to_s) do |novo|
      novo.assign_attributes(care: care, inbox: inbox)
    end
    new(path).abrir!(&envio)
  end

  def initialize(path)
    @path = path
    @care = path.care
    @channel = path.inbox.channel
  end

  # O bloco faz o envio: recebe { text:, modelo: } e devolve o resultado do InstagramPrivateReply.
  def abrir!
    resultado = yield com_o_botao('opening', 'opening_button')
    @path.update!(asked_at: Time.current, person_id: resultado[:recipient_id], conversation: resultado[:conversation],
                  without_button: !resultado[:com_botao])
    resultado
  rescue Crm::MetaAds::InstagramPrivateReply::Error => e
    # Sem resposta da Meta, o privado pode ter chegado: o botão dele precisa continuar valendo.
    @path.destroy! unless e.unconfirmed? || @path.asked_at
    raise
  end

  # texto: 'ask' ou 'not_yet', do dono; :unknown, quando a Meta não respondeu quem segue. `marcas`: o que muda no caminho
  # quando a mensagem sai, gravado junto com o fim do toque, para ele não ser atendido de novo.
  def perguntar!(texto, **marcas)
    pronta = com_o_botao(texto, 'ask_button')
    resultado = mandar(pronta[:modelo][:message])
    com_botao = true
    if pronta[:text] && Crm::MetaAds::InstagramPrivateReply.recusou_a_mensagem?(resultado)
      resultado = mandar({ text: pronta[:text] })
      com_botao = false
    end
    raise NaoSaiu unless resultado.ok

    @path.update!(without_button: !com_botao, **marcas, **TERMINOU)
    na_conversa!(resultado, com_botao ? pronta[:modelo][:texto] : pronta[:text])
  end

  def entregar!
    na_conversa = @path.file_sent_at.present? || mandar_o_arquivo
    botoes = MENSAGEM.new(@care, network: 'instagram').botoes_da_entrega(com_arquivo: !na_conversa)
    texto = @care.texto_do_privado
    mensagem = botoes.empty? ? { text: texto } : MENSAGEM.com_botoes(texto, botoes)
    resultado = mandar(mensagem)
    raise NaoSaiu unless resultado.ok

    @path.update!(received_at: Time.current, **TERMINOU)
    na_conversa!(resultado, MENSAGEM.na_conversa(texto, botoes))
  end

  # A conversa do caminho; se ela foi apagada, ou não chegou a ser gravada, a que a pessoa tem na caixa.
  def conversa
    @conversa ||= @path.conversation || Crm::MetaAds::InstagramPrivateReply.new(@channel).conversation_for(@path.person_id, nil).tap do |achada|
      @path.update!(conversation: achada)
    end
  end

  private

  # O texto do dono com um botão que volta para nós; e a saída sem botão, pedindo que a pessoa responda.
  def com_o_botao(texto, botao)
    corpo = texto == :unknown ? MENSAGEM.traduzir(@care.account, 'unknown') : @care.path_texts[texto]
    botoes = [{ type: 'postback', title: @care.path_texts[botao], payload: @path.payload(botao) }]
    responda = MENSAGEM.traduzir(@care.account, botao == 'opening_button' ? 'reply_to_get' : 'reply_when_following')
    sem_botao = "#{corpo}\n\n#{responda}"
    { text: (sem_botao if sem_botao.bytesize <= MENSAGEM::LIMITE_DO_TEXTO),
      modelo: { message: MENSAGEM.com_botoes(corpo, botoes), texto: MENSAGEM.na_conversa(corpo, botoes) } }
  end

  # true quando o arquivo foi para dentro da conversa. Se a Meta não aceita o tipo, ou o recusa, ele vai no botão.
  def mandar_o_arquivo
    tipo = tipo_na_conversa
    return false if tipo.nil?

    blob = @care.file.blob
    ActiveStorage::Current.url_options = Rails.application.routes.default_url_options if ActiveStorage::Current.url_options.blank?
    resultado = mandar({ attachment: { type: tipo, payload: { url: blob.url } } }, prazo: PRAZO_DO_ARQUIVO)
    return false if Crm::MetaAds::InstagramPrivateReply.recusou_a_mensagem?(resultado)
    raise NaoSaiu unless resultado.ok

    @path.update!(file_sent_at: Time.current, sending_at: nil)
    na_conversa!(resultado, nil, arquivo: { tipo: tipo, blob: blob })
    true
  end

  def tipo_na_conversa
    return unless @care.file.attached?

    blob = @care.file.blob
    NA_CONVERSA.find { |_, (limite, tipos)| tipos.include?(blob.content_type) && blob.byte_size <= limite }&.first
  end

  # A mensagem já saiu: uma falha ao gravá-la vai para o rastreador e não faz a pessoa receber de novo. Sem o id da Meta ela
  # não é gravada: o envio da caixa a mandaria outra vez.
  def na_conversa!(resultado, texto, arquivo: nil)
    mid = resultado.data['message_id'].presence
    return if mid.nil?

    eco = conversa.inbox.messages.find_by(source_id: mid)
    return eco.update!(content: texto || eco.content, content_attributes: eco.content_attributes.merge(marca)) if eco

    gravar!(mid, texto, arquivo)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @care.account).capture_exception
  end

  def gravar!(mid, texto, arquivo)
    mensagem = conversa.messages.new(account_id: conversa.account_id, inbox_id: conversa.inbox_id, message_type: :outgoing, status: :sent,
                                     content: texto, source_id: mid, content_attributes: marca)
    mensagem.attachments.new(account_id: conversa.account_id, file_type: arquivo[:tipo], file: arquivo[:blob]) if arquivo
    mensagem.save!
  end

  # A mesma marca do primeiro privado: a linha `private_reply` da IA.
  def marca
    registro = Crm::MetaAds::ComentariosIa::Registro
    acao = registro.acoes(@care.account_id).find_by(network: 'instagram', comment_id: @path.comment_id, action: 'private_reply')
    { registro::MARCA => acao&.id || @path.id }
  end

  # `sending_at` antes da chamada: o job que voltar depois de o processo morrer aqui não manda de novo (Toque).
  def mandar(mensagem, prazo: Instagram::CommentsClient::TIMEOUT_SECONDS)
    @path.update!(sending_at: Time.current)
    Instagram::CommentsClient.new(@channel, timeout: prazo).send_message(@path.person_id, mensagem)
  end
end
