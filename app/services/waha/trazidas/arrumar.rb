# Depois que o conector para de entregar, arruma as conversas em que entrou mensagem (Waha::Trazidas::Retrato), conta quem ficou
# sem resposta e só então muda a situação da importação (#3326).
#
# Pode rodar de novo, porque o processo caiu no meio ou porque a pessoa continuou de onde parou. De cada conversa fica guardado
# { antes, depois, ate, mexida }: como estava antes da primeira vez, como ficou, e até que mensagem trazida já foi arrumada.
# - ninguém mexeu nela desde então: a conta é refeita a partir do "antes", e o resultado é o mesmo;
# - alguém mexeu: parte de como está agora, e só a mensagem que entrou depois pode abri-la ou deixá-la não lida de novo. O que a
#   equipe já leu e resolveu fica.
class Waha::Trazidas::Arrumar
  LOTE = 50

  def initialize(trazida)
    @trazida = trazida
  end

  def perform
    return unless @trazida.arrumando?

    sem_resposta = conversas.each_slice(LOTE).sum { |ids| arrumar(ids) }
    Conversations::UnreadCounts::FilteredCountInvalidator.new(@trazida.account).conversation_changed!
    terminar(sem_resposta)
  end

  private

  def terminar(sem_resposta)
    @trazida.with_lock do
      next unless @trazida.arrumando?

      @trazida.update!(situacao: @trazida.desfecho, sem_resposta: sem_resposta)
      Rails.logger.info("[waha][trazida] terminou trazida=#{@trazida.id} inbox=#{@trazida.inbox_id} situacao=#{@trazida.situacao} " \
                        "trazidas=#{@trazida.trazidas} ja_existiam=#{@trazida.ja_existiam} falharam=#{@trazida.falharam} " \
                        "sem_resposta=#{sem_resposta}")
    end
  end

  # Um dia por vez, pela conta e pela data, que têm índice: a marca da importação não tem, e 90 dias de uma vez passariam do
  # tempo do banco numa conta grande.
  def conversas
    dia = @trazida.periodo_inicio
    ids = Set.new
    while dia <= @trazida.periodo_fim
      ids.merge(Message.unscoped.where(account_id: @trazida.account_id, inbox_id: @trazida.inbox_id, created_at: dia...(dia + 1.day))
                       .importadas(@trazida.id).distinct.pluck(:conversation_id))
      dia += 1.day
    end
    ids.sort
  end

  # Um lote por transação: com as linhas travadas, nada muda no meio, e o "antes" é gravado junto com a mudança. A linha da
  # importação também, para duas execuções não apagarem o "antes" uma da outra. Devolve quantas ficaram sem resposta.
  def arrumar(ids)
    arrumadas = Conversation.transaction do
      @trazida.lock!
      next [] unless @trazida.arrumando?

      travadas = Conversation.where(id: ids).order(:id).lock.includes(:contact, inbox: :channel).to_a
      feitas = travadas.map { |conversa| [conversa, *arrumar_uma(conversa)] }
      guardar!(feitas.to_h { |conversa, registro, _| [conversa.id.to_s, registro] })
      feitas
    end
    recontar(arrumadas.map(&:first))
    arrumadas.count { |_, _, sem_resposta| sem_resposta }
  end

  # [o que fica guardado, o cliente ficou sem resposta?]
  def arrumar_uma(conversa)
    atual = Waha::Trazidas::Retrato.de(conversa)
    registro = @trazida.conversas[conversa.id.to_s] || { 'antes' => atual, 'depois' => atual, 'ate' => 0, 'mexida' => false }
    mexida = registro['mexida'] || registro['depois'] != atual
    retrato = retrato_de(conversa, registro, (atual if mexida))
    novo = retrato.novo
    Waha::Trazidas::Retrato.gravar!(conversa, novo)
    atualizar_contato(conversa, novo)
    [registro.merge('depois' => novo, 'ate' => conversa.messages.importadas(@trazida.id).maximum(:id).to_i, 'mexida' => mexida),
     retrato.sem_resposta?]
  end

  def retrato_de(conversa, registro, mexida)
    return Waha::Trazidas::Retrato.new(conversa, @trazida, base: mexida, arrumada_ate: registro['ate']) if mexida

    abriu_em = registro['depois']['status_changed_at'] if registro['antes']['status'] != registro['depois']['status']
    Waha::Trazidas::Retrato.new(conversa, @trazida, base: registro['antes'], aberta_em: abriu_em)
  end

  # O contato que nasceu aqui nunca teve atividade ao vivo.
  def atualizar_contato(conversa, retrato)
    contato = conversa.contact
    return unless contato && contato.additional_attributes.to_h[Waha::Trazida::CHAVE] == @trazida.id

    contato.update_columns(last_activity_at: [contato.last_activity_at, Time.zone.parse(retrato['last_activity_at'])].compact.max) # rubocop:disable Rails/SkipsModelValidations
  end

  # `ultimo_sinal_em` diz que está andando (Waha::Trazidas::Fila).
  def guardar!(registros)
    @trazida.update!(conversas: @trazida.conversas.merge(registros), ultimo_sinal_em: Time.current)
  end

  def recontar(conversas)
    return unless @trazida.account.feature_enabled?('conversation_unread_counts')

    conversas.each { |conversa| Conversations::UnreadCounts::Refresher.new(conversa).perform }
  end
end
