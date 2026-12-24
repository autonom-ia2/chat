# A memória do contato acompanha a troca de número da ficha (#4161), com a regra do histórico (Carteira::CorteDoHistorico): sai o fato que se
# apoia em mensagem de antes do corte. O que não aponta mensagem nenhuma vale pela data em que foi registrado. Nada é apagado: a equipe
# continua vendo os fatos no card, e a ficha que não trocou de número lê a memória inteira.
module Crm::Memoria::Leitor::DepoisDaTroca
  # fatos: relation. -> relation.
  def self.dos(fatos, conversation)
    corte = Carteira::CorteDoHistorico.ultimo(conversation)
    return fatos if corte.nil?

    lidos = fatos.pluck(:id, :prova_message_ids, :registrado_em)
    provas = Message.where(account_id: conversation.account_id, id: lidos.flat_map(&:second).uniq)
    guardadas = provas.pluck(:id)
    de_antes = guardadas - Carteira::CorteDoHistorico.na_ficha(provas, conversation).pluck(:id)
    fora = lidos.filter_map do |id, provas_dele, registrado_em|
      apoio = provas_dele & guardadas
      id if apoio.any? ? apoio.intersect?(de_antes) : registrado_em < corte
    end
    fatos.where.not(id: fora)
  end
end
