# A conversa que a IA lê na revisão (#3158, B8b), inteira (#4082). Antes ela via as 3 primeiras mensagens e as 5 últimas, e o
# motivo de uma venda perdida costuma estar no meio.
#
# Uma conversa quase sempre cabe numa parte. A maior vem em partes, na ordem, e o `Revisor` leva de uma para a outra o que já
# concluiu. Só a que passa de `MAX_PARTES` (milhares de mensagens, um grupo) fica com o começo e o fim, e diz quantas faltaram.
#
# Entram as mensagens do cliente, da equipe e do robô, o que foi dito em áudio (a transcrição) e as notas internas, que quem
# pede a revisão também vê. Ficam de fora as encaminhadas, as apagadas (também as que o cliente apagou no WhatsApp) e as sem
# texto nenhum. E-mail e telefone saem pela `Revisoes::Mascara`.
class Autonomia::Guide::Revisoes::Leitor
  POR_PARTE = 120_000
  MAX_PARTES = 5
  # Uma mensagem sozinha: um log colado guarda o começo e o fim.
  POR_MENSAGEM = 40_000
  PAPEIS = { 'Contact' => 'cliente', 'User' => 'equipe' }.freeze

  def initialize(conversa)
    @conversa = conversa
    contato = conversa.contact
    @mascara = ::Autonomia::Guide::Revisoes::Mascara.new(literais: [contato&.email, contato&.phone_number].compact)
  end

  # -> uma entrada para cada chamada de IA.
  def partes
    todas = em_partes
    lidas = todas.size > MAX_PARTES ? [todas.first, *todas.last(MAX_PARTES - 1)] : todas
    omitidas = mensagens.size - lidas.sum(&:size)
    lidas.each_with_index.map do |desta, posicao|
      { status: @conversa.status, parte: "#{posicao + 1} de #{lidas.size}", mensagens_omitidas: omitidas, mensagens: desta }
    end
  end

  def vazia? = mensagens.empty?

  private

  def em_partes
    gasto = 0
    mensagens.slice_before do |mensagem|
      gasto += mensagem[:texto].size
      (gasto > POR_PARTE).tap { |abre| gasto = mensagem[:texto].size if abre }
    end.to_a
  end

  def mensagens
    @mensagens ||= legiveis.reorder(created_at: :asc, id: :asc)
                           .pluck(:id, :content, :sender_type, :private).filter_map do |id, texto, quem, interna|
      dito = [texto, *faladas[id]].compact_blank.join("\n")
      { id: id, de: interna ? 'nota interna' : papel(quem), texto: cabendo(@mascara.call(dito)) } if dito.present?
    end
  end

  # A que o cliente apagou no WhatsApp guarda o texto original com `deleted_by_contact_at`: fica de fora.
  def legiveis
    escopo = @conversa.messages.where(message_type: %w[incoming outgoing]).not_forwarded
                      .where("((messages.content_attributes #>> '{}')::jsonb ->> 'deleted_by_contact_at') IS NULL")
    escopo.respond_to?(:not_deleted) ? escopo.not_deleted : escopo
  end

  # O que foi dito nos áudios: { id da mensagem => [transcrições] }.
  def faladas
    @faladas ||= Attachment.where(message_id: legiveis.reorder(nil).select(:id), file_type: :audio).order(:id).pluck(:message_id, :meta)
                           .group_by(&:first).transform_values { |anexos| anexos.filter_map { |_, meta| meta.to_h['transcribed_text'] } }
  end

  def cabendo(texto)
    return texto if texto.size <= POR_MENSAGEM

    metade = POR_MENSAGEM / 2
    "#{texto.first(metade)}\n[... #{texto.size - (2 * metade)} caracteres cortados ...]\n#{texto.last(metade)}"
  end

  def papel(quem) = PAPEIS.fetch(quem.to_s) { quem ? 'robô' : 'sistema' }
end
