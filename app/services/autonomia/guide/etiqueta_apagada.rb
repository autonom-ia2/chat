# A etiqueta que o Guia apagou volta com o Desfazer, e com ela as conversas e os contatos que a usavam (#4085).
#
# A plataforma tira a etiqueta deles num job, por SQL, onde o caderno não chega. Por isso quem a usava é lido antes de ela
# sair e fica na própria mudança (`Mudanca#antes`), ao lado da linha da etiqueta.
class Autonomia::Guide::EtiquetaApagada
  EM_USO = 'em_uso'.freeze
  USAM = { 'Conversation' => :conversations, 'Contact' => :contacts }.freeze
  LOTE = 1000

  # -> { 'em_uso' => { 'Conversation' => [[id da conversa, id do vínculo]], 'Contact' => [...] } }; {} quando não é uma etiqueta.
  # O vínculo volta com o mesmo id: é por ele que o desfazer do pedido que pôs a etiqueta o acha.
  def self.em_uso(objeto)
    return {} unless objeto.is_a?(::Label)

    { EM_USO => USAM.to_h do |tipo, lista|
      da_conta = objeto.account.public_send(lista).select(:id)
      [tipo, marcados(tipo, objeto.title).where(taggable_id: da_conta).pluck(:taggable_id, :id)]
    end }
  end

  def self.marcados(tipo, titulo)
    ::ActsAsTaggableOn::Tagging.joins(:tag).where(context: 'labels', taggable_type: tipo, tags: { name: titulo })
  end

  def initialize(account, mudanca)
    @account = account
    @etiqueta = account.labels.find_by(id: mudanca.record_id)
    @em_uso = mudanca.antes[EM_USO].to_h
  end

  # Sem callback, como a plataforma a tirou: ninguém pôs a etiqueta agora, e nenhuma automação pode disparar por isso.
  def devolver
    return if @etiqueta.nil?

    @em_uso.each do |tipo, vinculos|
      vinculos.each_slice(LOTE) do |lote|
        ::Labels::Trava.com(@account) { marcar(tipo, @account.public_send(USAM.fetch(tipo)).where(id: lote.map(&:first)).pluck(:id), lote.to_h) }
      end
    end
  end

  private

  # Quem já está com ela (o job ainda não a tirou, ou alguém a pôs de volta) não a ganha de novo. A cópia da conversa é
  # refeita em todas: a plataforma pode ter caído depois de mudar a cópia e antes de tirar a etiqueta.
  # Quem já desfez o pedido que a pôs, antes de este job rodar, também não: a etiqueta voltaria a quem a pessoa a tirou.
  def marcar(tipo, ids, vinculos)
    faltam = ids - self.class.marcados(tipo, @etiqueta.title).where(taggable_id: ids).pluck(:taggable_id)
    tirados = tirados_no_desfazer(vinculos.values_at(*faltam))
    linhas = faltam.reject { |id| tirados.include?(vinculos[id]) }.map do |id|
      { id: vinculos[id], tag_id: tag.id, taggable_type: tipo, taggable_id: id, context: 'labels', created_at: Time.current }
    end
    ::ActsAsTaggableOn::Tagging.insert_all(linhas) if linhas.any? # rubocop:disable Rails/SkipsModelValidations
    ::Autonomia::Guide::CopiaDasEtiquetas.refazer(@account, ids) if tipo == 'Conversation'
  end

  def tirados_no_desfazer(vinculos)
    ::Autonomia::Guide::Mudanca.joins(:execucao).merge(::Autonomia::Guide::Execucao.where(account: @account).where.not(desfeita_em: nil))
                               .where(operacao: 'create', record_type: 'ActsAsTaggableOn::Tagging', record_id: vinculos).pluck(:record_id).to_set
  end

  def tag = @tag ||= ::ActsAsTaggableOn::Tag.find_or_create_all_with_like_by_name(@etiqueta.title).first
end
