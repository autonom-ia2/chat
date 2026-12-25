# A conversa que a IA lê na revisão (#3158, B8b), inteira (#4082). Antes ela via as 3 primeiras mensagens e as 5 últimas, e o
# motivo de uma venda perdida costuma estar no meio.
#
# Uma conversa quase sempre cabe numa parte. A maior vem em partes, na ordem, e o `Revisor` leva de uma para a outra o que já
# concluiu. Só a que passa de `MAX_PARTES` (milhares de mensagens, um grupo) fica com o começo e o fim, e diz quantas faltaram.
#
# Entram as mensagens do cliente, da equipe e do robô, o que foi dito em áudio, o arquivo que alguém mandou (com o que a
# plataforma já leu dele) e as notas internas, que quem pede a revisão também vê. Ficam de fora as encaminhadas, as apagadas
# (também as que o cliente apagou no WhatsApp) e as vazias. E-mail e telefone saem pela `Revisoes::Mascara`.
#
# O áudio que ninguém transcreveu ainda é transcrito aqui, e o texto fica gravado nele: a próxima leitura não paga de novo.
class Autonomia::Guide::Revisoes::Leitor
  POR_PARTE = 120_000
  MAX_PARTES = 5
  # Uma mensagem sozinha: um log colado guarda o começo e o fim.
  POR_MENSAGEM = 40_000
  # Quanto a conversa pode gastar transcrevendo, dentro da trava do `RevisaoJob`. Passou disto, o áudio que falta aparece como
  # não transcrito.
  TEMPO_DE_AUDIO = 60.seconds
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

  # Sem transcrever nada: só confere se há o que ler.
  def vazia? = legiveis.where.not(content: [nil, '']).or(legiveis.where(::Crm::Ai::LeitorDeMidia.com_anexo)).none?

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
      dito = [texto, *dos_anexos[id]].compact_blank.join("\n")
      { id: id, de: interna ? 'nota interna' : papel(quem), texto: cabendo(@mascara.call(dito)) } if dito.present?
    end
  end

  # A que o cliente apagou no WhatsApp guarda o texto original com `deleted_by_contact_at`: fica de fora.
  def legiveis
    escopo = @conversa.messages.where(message_type: %w[incoming outgoing]).not_forwarded
                      .where("((messages.content_attributes #>> '{}')::jsonb ->> 'deleted_by_contact_at') IS NULL")
    escopo.respond_to?(:not_deleted) ? escopo.not_deleted : escopo
  end

  # O que foi dito e mandado nos anexos: { id da mensagem => [textos] }.
  def dos_anexos
    @dos_anexos ||= Attachment.where(message_id: legiveis.reorder(nil).select(:id)).order(:id).preload(:message, file_attachment: :blob)
                              .group_by(&:message_id).transform_values { |anexos| anexos.filter_map { |anexo| texto_do(anexo) } }
  end

  def texto_do(anexo)
    (transcrito(anexo) if anexo.audio?).presence || ::Crm::Ai::TextoDaMidia.fragmento(anexo, pdf: true)
  end

  def transcrito(anexo)
    gravado = anexo.meta.to_h['transcribed_text']
    return gravado if gravado.present?

    @ate ||= TEMPO_DE_AUDIO.from_now
    ::Autonomia::Guide::LeitorDeMidia.new(account: @conversa.account).ler_anexo(anexo) if Time.current < @ate
  rescue StandardError => e
    # Um áudio que não abriu não derruba a conversa: ele aparece como não transcrito.
    Rails.logger.warn("[autonomia][guide][revisao] conversa=#{@conversa.id} anexo=#{anexo.id} #{e.class}")
    nil
  end

  def cabendo(texto)
    return texto if texto.size <= POR_MENSAGEM

    metade = POR_MENSAGEM / 2
    "#{texto.first(metade)}\n[... #{texto.size - (2 * metade)} caracteres cortados ...]\n#{texto.last(metade)}"
  end

  def papel(quem) = PAPEIS.fetch(quem.to_s) { quem ? 'robô' : 'sistema' }
end
