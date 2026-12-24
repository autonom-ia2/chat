# A mensagem do lembrete da renovação (#4143) para um cliente. Vai na conversa aberta mais recente dele nessa caixa, ou numa
# nova quando não há nenhuma. Dentro da janela de 24 h, e sempre no WhatsApp conectado pelo celular, sai o texto; fora dela, o
# modelo que a Meta aprovou (Modelos), com os dois botões. Vai sem remetente e não mexe em quem cuida da conversa.
#
# `impedimento` é conferido antes. ESPERAR: a caixa desconectou, a equipe e o cliente estão conversando (houve mensagem há pouco),
# nenhum modelo pode sair ainda ou o conector não respondeu; a próxima passada da rotina tenta de novo. SEM_WHATSAPP: o número
# do cliente não tem WhatsApp, e insistir não adianta. `espera?` é a parte que não fala com ninguém de fora. O número que o
# conector recusou espera DESCANSO: a recusa pode ser dele ou da conexão, e ele não toma a vaga dos outros a cada passada. Corrigido o
# telefone na ficha, o número novo é tentado logo.
#
# No oficial, o destino é o número guardado no vínculo do cliente com a caixa: só serve o vínculo do telefone que a ficha tem
# hoje. O antigo pode ser de outra pessoa.
class Carteira::Renovacao::AvisoAoCliente::Envio
  Aviso = Carteira::Renovacao::AvisoAoCliente
  Numero = Crm::BookingV2::Notices::WahaChat
  CONVERSANDO = 2.hours
  ESPERAR = :esperar
  SEM_WHATSAPP = 'no_whatsapp'.freeze
  RECUSADO = 'waha_refused'.freeze
  DESCANSO = 12.hours

  # vez: Destinatarios::Vez.
  def initialize(caixa, contato, vez)
    @caixa = caixa
    @contato = contato
    @vez = vez
  end

  # -> nil quando pode sair.
  def impedimento
    return ESPERAR if espera?

    do_numero if livre? && conversa.nil?
  end

  # passos: os ids dos passos da história que a mensagem cumpre. -> a mensagem.
  def mandar(passos)
    destino = conversa || abrir_conversa
    params = { content: Aviso::Texto.preencher(momento, valores), private: false, message_type: 'outgoing',
               content_attributes: { Aviso::MARCA => { passos: passos } }, template_params: (do_modelo unless livre?) }.compact
    Autonomia::LiteralMessageBuilder.new(nil, destino, ActionController::Parameters.new(params),
                                         literal_content: true, literal_template_params: !livre?).perform
  end

  # A ficha pode ter perdido o telefone depois que a passada escolheu quem recebe.
  def espera?
    return true if @caixa.nil? || @contato.phone_number.blank?

    Aviso.caiu?(@caixa) || conversando? || (livre? ? descansando? : modelo.nil?)
  end

  private

  # O cliente nesta caixa.
  def vinculos
    todos = ContactInbox.where(contact_id: @contato.id, inbox_id: @caixa.id)
    Aviso.oficial?(@caixa) ? todos.where(source_id: numeros_da_ficha) : todos
  end

  # Com e sem o nono dígito, como o WhatsApp guarda o número brasileiro.
  def numeros_da_ficha
    Crm::BookingV2::PhoneLookup.candidates(@contato.phone_number).map { |numero| numero.delete_prefix('+') }
  end

  def conversa
    return @conversa if defined?(@conversa)

    @conversa = Conversation.where(account_id: @caixa.account_id, inbox_id: @caixa.id, contact_id: @contato.id)
                            .where(contact_inbox_id: vinculos.select(:id), status: %i[open pending]).order(:id).last
  end

  def conversando?
    conversa.present? && conversa.messages.exists?(message_type: %i[incoming outgoing], created_at: CONVERSANDO.ago..)
  end

  # No WhatsApp conectado pelo celular, a primeira conversa pergunta antes qual é o chat deste telefone.
  def do_numero
    motivo = Numero.new(inbox: @caixa, contact: @contato).prepare
    Redis::Alfred.set(descanso, este_numero, ex: DESCANSO.to_i) if motivo == RECUSADO
    motivo == SEM_WHATSAPP ? motivo : (ESPERAR if motivo)
  end

  def descansando?
    conversa.nil? && Redis::Alfred.get(descanso) == este_numero
  end

  def descanso
    "carteira:lembrete_recusado:#{@caixa.id}:#{@contato.id}"
  end

  # Só o resumo: o telefone não fica no Redis.
  def este_numero
    Digest::SHA256.hexdigest(@contato.phone_number)
  end

  def livre?
    return @livre if defined?(@livre)

    @livre = !Aviso.oficial?(@caixa) || (conversa.present? && Crm::FollowUps::MessagingWindow.new(conversa).can_send_session_message?)
  end

  def modelo
    @modelo ||= Aviso::Modelos.para(@caixa, @vez.marco, @contato)
  end

  def momento
    livre? ? @vez.marco : modelo.first
  end

  def valores
    @valores ||= Aviso::Texto.valores(@contato, @vez.apolices)
  end

  def do_modelo
    pronto = modelo.last
    botoes = pronto[:botoes].map { |botao| { type: 'quick_reply', payload: botao['payload'] } }
    { name: pronto[:nome], language: pronto[:idioma], processed_params: { body: valores, buttons: botoes } }
  end

  def abrir_conversa
    contact_inbox = vinculos.order(:id).last || ContactInboxBuilder.new(contact: @contato, inbox: @caixa, source_id: nil).perform
    ConversationBuilder.new(params: ActionController::Parameters.new(status: 'open'), contact_inbox: contact_inbox).perform
  end
end
