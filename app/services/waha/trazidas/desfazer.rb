# Desfaz uma importação terminada (#3326). Tarefa nossa, com OK próprio a cada uso (`rails waha:trazida_desfazer`): apaga as
# mensagens que vieram nela, devolve cada conversa a como estava, e apaga as conversas e os contatos que nasceram ali e ficaram
# vazios. Conversa em que alguém mexeu depois fica como está, só sem as mensagens trazidas. A que não chegou a ser arrumada
# nunca mudou: só perde as mensagens.
#
# Primeiro o conector esquece as mensagens: sem isso, trazer de novo responderia "já existia" para todas.
class Waha::Trazidas::Desfazer
  LOTE = 200
  CONTAGEM = { mensagens: 0, conversas_devolvidas: 0, conversas_apagadas: 0, contatos_apagados: 0 }.freeze

  class EmAndamento < StandardError; end

  def initialize(trazida, avisar_conector: true)
    @trazida = trazida
    @avisar_conector = avisar_conector
  end

  # -> quantos, com as chaves de CONTAGEM
  def perform
    raise EmAndamento if @trazida.ativa?

    @contagem = CONTAGEM.dup
    esquecer_no_conector if @avisar_conector
    conversas.each { |id| desfazer(id) }
    Conversations::UnreadCounts::FilteredCountInvalidator.new(@trazida.account).conversation_changed!
    @trazida.update!(situacao: :desfeita)
    @contagem
  end

  private

  # As que têm mensagem trazida, e as arrumadas que a equipe já esvaziou.
  def conversas
    @conversas ||= @trazida.conversas_com_mensagens | @trazida.conversas.keys.map(&:to_i)
  end

  def esquecer_no_conector
    entrega = Waha::Trazidas::Entrega.new(@trazida)
    conversas.each_slice(LOTE) do |ids|
      Message.unscoped.where(conversation_id: ids).importadas(@trazida.id).in_batches(of: LOTE) { |lote| entrega.esquecer!(lote.ids) }
    end
  end

  def desfazer(conversa_id)
    conversa = Conversation.find_by(id: conversa_id)
    return if conversa.nil?

    contato = conversa.contact
    conversa.with_lock do
      apagar_mensagens(conversa)
      sobrou?(conversa) ? devolver(conversa) : apagar_conversa(conversa)
    end
    recontar(conversa) unless conversa.destroyed?
    apagar_contato(contato) if contato
  end

  def apagar_mensagens(conversa)
    conversa.messages.importadas(@trazida.id).find_each do |mensagem|
      mensagem.destroy!
      @contagem[:mensagens] += 1
    end
  end

  def sobrou?(conversa)
    conversa.additional_attributes.to_h[Waha::Trazida::CHAVE] != @trazida.id || conversa.messages.exists? || conversa.crm_cards.exists?
  end

  def devolver(conversa)
    antes, depois, mexida = @trazida.conversas[conversa.id.to_s]&.values_at('antes', 'depois', 'mexida')
    return if antes.nil? || mexida || Waha::Trazidas::Retrato.de(conversa) != depois

    Waha::Trazidas::Retrato.gravar!(conversa, antes)
    @contagem[:conversas_devolvidas] += 1
  end

  def apagar_conversa(conversa)
    conversa.destroy!
    @contagem[:conversas_apagadas] += 1
  end

  # Só o contato que nasceu aqui e em que ninguém mexeu. A marca sozinha não basta: ao juntar dois contatos, o que fica a herda.
  def apagar_contato(contato)
    return if contato.additional_attributes.to_h[Waha::Trazida::CHAVE] != @trazida.id || contato.created_at < @trazida.created_at
    return if contato.updated_at > contato.created_at || contato.labels.exists? || em_uso?(contato)

    contato.destroy!
    @contagem[:contatos_apagados] += 1
  end

  def em_uso?(contato)
    Conversation.exists?(contact_id: contato.id) || [contato.crm_cards, contato.notes, contato.apolices].any?(&:exists?)
  end

  def recontar(conversa)
    return unless @trazida.account.feature_enabled?('conversation_unread_counts')

    Conversations::UnreadCounts::Refresher.new(conversa.reload).perform
  end
end
