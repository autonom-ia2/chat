# A memória do contato acompanha a troca de número da ficha (#4161), com a regra do histórico (Carteira::CorteDoHistorico): sai o fato que se
# apoia em mensagem de antes do corte, e o do pedido encerrado cujo card é de antes. O que não aponta nem mensagem nem card vale pela data em
# que foi registrado. Nada é apagado: a equipe continua vendo os fatos no card, e a ficha que não trocou de número lê a memória inteira.
module Crm::Memoria::Leitor::DepoisDaTroca
  module_function

  # fatos: relation. -> relation, só com os que foram conferidos aqui: o que for gravado neste meio-tempo fica para a próxima leitura.
  def dos(fatos, conversation)
    corte = Carteira::CorteDoHistorico.ultimo(conversation)
    return fatos if corte.nil?

    lidos = fatos.to_a
    com_apoio, sem_apoio = lidos.partition { |fato| fato.prova_message_ids.any? }
    fora = de_mensagem_antiga(com_apoio, conversation) + de_card_antigo(lidos, corte) + sem_apoio.select { |fato| fato.registrado_em < corte }
    fatos.where(id: (lidos - fora).map(&:id))
  end

  # O dado que a IA deixou de ler, dito de novo depois da troca com o mesmo valor. -> os ids das mensagens que provam a versão nova
  # (Gravador), ou [] quando ele não precisa de outra. A avaliação lê a conversa inteira e pode citar também mensagem de antes: aí só valem
  # as de agora em que o valor está escrito, e o item dele, como a placa, tem de estar nelas também: o de antes é de outra pessoa.
  def provas_de_agora(fato, prova_message_ids)
    provas = Message.where(account_id: fato.account_id, id: prova_message_ids)
    conversa = provas.order(:id).last&.conversation
    return [] if conversa.nil? || dos(Crm::MemoriaFato.where(id: fato.id), conversa).exists?

    de_agora = Carteira::CorteDoHistorico.na_ficha(provas, conversa).includes(:attachments).order(:id).to_a
    de_agora = que_provam(fato, de_agora) if de_agora.size < provas.count
    de_agora.map(&:id)
  end

  def que_provam(fato, provas)
    return [] if fato.item_ref.present? && !escrito?(fato.item_ref, provas)

    provas.select { |prova| escrito?(fato.valor, [prova]) }
  end

  def escrito?(dado, provas) = Crm::Memoria::Normal.contido?(dado, provas.map { |prova| Crm::Memoria::Normal.texto_da_mensagem(prova) })

  def de_mensagem_antiga(fatos, conversation)
    provas = Message.where(account_id: conversation.account_id, id: fatos.flat_map(&:prova_message_ids).uniq)
    de_agora = Carteira::CorteDoHistorico.na_ficha(provas, conversation).pluck(:id)
    fatos.reject { |fato| (fato.prova_message_ids - de_agora).empty? }
  end

  # O pedido encerrado (Crm::Memoria::Fechamento) leva o item do card, como a placa, com a data do encerramento.
  def de_card_antigo(fatos, corte)
    encerrados = fatos.select { |fato| fato.tipo == 'pedido_encerrado' }.index_by { |fato| fato.item_ref.delete_prefix('card:').to_i }
    encerrados.values_at(*Crm::Card.where(id: encerrados.keys, created_at: ...corte).pluck(:id))
  end

  private_class_method :que_provam, :escrito?, :de_mensagem_antiga, :de_card_antigo
end
