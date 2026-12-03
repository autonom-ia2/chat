# Depois que o conector para de entregar, arruma as conversas em que entrou mensagem (Waha::Trazidas::Retrato), conta quem ficou
# sem resposta e só então muda a situação da importação (#3326).
#
# Pode rodar de novo, porque o processo caiu no meio ou porque a pessoa continuou de onde parou:
# - como a conversa estava antes é guardado uma vez só, na primeira;
# - se ninguém mexeu nela desde então, a conta é refeita a partir desse antes, e o resultado é o mesmo;
# - se alguém mexeu, parte de como ela está agora.
class Waha::Trazidas::Arrumar
  LOTE = 50

  def initialize(trazida)
    @trazida = trazida
  end

  def perform
    return unless @trazida.trazendo? && @trazida.desfecho

    sem_resposta = conversas.each_slice(LOTE).sum { |ids| arrumar(ids) }
    Conversations::UnreadCounts::FilteredCountInvalidator.new(@trazida.account).conversation_changed!
    @trazida.update!(situacao: @trazida.desfecho, sem_resposta: sem_resposta)
    Rails.logger.info("[waha][trazida] terminou trazida=#{@trazida.id} inbox=#{@trazida.inbox_id} situacao=#{@trazida.situacao} " \
                      "trazidas=#{@trazida.trazidas} ja_existiam=#{@trazida.ja_existiam} falharam=#{@trazida.falharam} " \
                      "sem_resposta=#{sem_resposta}")
  end

  private

  # Pela conta e pela data, que têm índice: a marca da importação não tem.
  def conversas
    Message.unscoped.where(account_id: @trazida.account_id, inbox_id: @trazida.inbox_id,
                           created_at: @trazida.periodo_inicio..@trazida.periodo_fim)
           .importadas(@trazida.id).distinct.pluck(:conversation_id).sort
  end

  # Um lote por transação: com as linhas travadas, nada muda no meio, e o "antes" é gravado junto com a mudança. A linha da
  # importação também, para duas execuções não apagarem o "antes" uma da outra. Devolve quantas ficaram sem resposta.
  def arrumar(ids)
    arrumadas = Conversation.transaction do
      @trazida.lock!
      travadas = Conversation.where(id: ids).order(:id).lock.includes(:contact, inbox: :channel).to_a
      feitas = travadas.map { |conversa| [conversa, arrumar_uma(conversa)] }
      guardar!(feitas.to_h { |conversa, (registro, _)| [conversa.id.to_s, registro] })
      feitas
    end
    recontar(arrumadas.map(&:first))
    arrumadas.count { |_, (_, sem_resposta)| sem_resposta }
  end

  def arrumar_uma(conversa)
    atual = Waha::Trazidas::Retrato.de(conversa)
    antes, depois = @trazida.conversas[conversa.id.to_s]&.values_at('antes', 'depois')
    intocada = depois == atual
    retrato = Waha::Trazidas::Retrato.new(conversa, @trazida, base: intocada ? antes : atual,
                                                              aberta_em: (depois['status_changed_at'] if intocada && abriu?(antes, depois)))
    novo = retrato.novo
    Waha::Trazidas::Retrato.gravar!(conversa, novo)
    atualizar_contato(conversa, novo)
    [{ 'antes' => antes || atual, 'depois' => novo }, retrato.sem_resposta?]
  end

  def abriu?(antes, depois)
    antes['status'] != depois['status']
  end

  # O contato que nasceu aqui nunca teve atividade ao vivo.
  def atualizar_contato(conversa, retrato)
    contato = conversa.contact
    return unless contato && contato.additional_attributes.to_h[Waha::Trazida::CHAVE] == @trazida.id

    contato.update_columns(last_activity_at: [contato.last_activity_at, Time.zone.parse(retrato['last_activity_at'])].compact.max) # rubocop:disable Rails/SkipsModelValidations
  end

  def guardar!(registros)
    @trazida.update!(conversas: @trazida.conversas.merge(registros))
  end

  def recontar(conversas)
    return unless @trazida.account.feature_enabled?('conversation_unread_counts')

    conversas.each { |conversa| Conversations::UnreadCounts::Refresher.new(conversa).perform }
  end
end
