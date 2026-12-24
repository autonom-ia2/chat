# O que as duas voltas do agente com a resposta do seguro têm em comum: a apólice foi lida (`ResponderAoEventoDaCobertura`) e a equipe resolveu
# o que faltava (`Carteira::ComAEquipe::Responder`), as duas sobre o `ResponderAoEvento`.
#
# O AVISO, que só o modelo lê, vai no contexto do turno (#4148): no lugar da mensagem do cliente, a regra contra quem tenta mandar no agente o
# recusava, e o cliente lia a recusa. Ali fica uma frase neutra, e a pergunta está no histórico, que aqui traz também o que ele falou em áudio.
#
# A RESPOSTA QUE NÃO RESPONDE não sai (`DesfechoDaVolta`): vira silêncio, que no turno de evento é falha.
#
# O PDF DA APÓLICE que o turno mandaria e não saiu cala a fala também: ela diria que foi.
module Autonomia::Agents::Operate::VoltaDoSeguro
  Desfecho = ::Autonomia::Agents::Operate::DesfechoDaVolta
  ENTREGA_DO_PDF = ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  AUDIO_TRANSCRITO = ::Autonomia::Agents::Operate::NoMeioDoTurno::AUDIO_TRANSCRITO
  NO_LUGAR_DA_FALA = '(Responda agora a pergunta que ficou aberta.)'.freeze

  private

  def query = NO_LUGAR_DA_FALA

  # Cada áudio do cliente no lugar dele na conversa: a pergunta pode ser anterior à última mensagem (a placa, o CPF).
  def history
    super.zip(recent_messages).map do |item, mensagem|
      falado = em_audio[mensagem&.id]
      next item if falado.nil?

      item.merge(content: [item[:content].presence, *falado.map { |texto| "#{AUDIO_TRANSCRITO}#{texto}" }].compact.join("\n"))
    end
  end

  def nota = @evento.nota_do_sistema

  def contexto_do_turno_com_passagem = [super, nota].compact.join("\n\n")

  # A busca na base procura a pergunta que ficou aberta, e não a frase acima.
  def pergunta_da_busca(question)
    aberta = @conversation.messages.incoming.find_by(id: @evento.mensagem_id)
    [aberta&.content, *em_audio[aberta&.id]].compact_blank.join("\n").presence || question
  end

  def preparar_a_entrega
    super
    delivery.volta = Desfecho.new(desfechos_aceitos)
  end

  def motivo_do_silencio(result)
    super || (Desfecho::NAO_RESPONDEU if delivery.volta&.recusado?)
  end

  # { id da mensagem => [o que já foi transcrito dela] }, no turno em que ela chegou.
  def em_audio
    @em_audio ||= Attachment.where(message_id: recent_messages.select(&:incoming?).map(&:id)).order(:id).group_by(&:message_id)
                            .transform_values { |anexos| anexos.filter_map { |anexo| falado_em(anexo) } }.compact_blank
  end

  def falado_em(anexo) = anexo.meta.to_h['transcribed_text'].presence

  def pdf_antes_no_canal
    super || (silencio('pdf_nao_saiu') if faltou_o_pdf?)
  end

  def faltou_o_pdf?
    cartoes_antes.any? do |cartao|
      ENTREGA_DO_PDF.cartao?(cartao) && ::Autonomia::Agents::Operate::CartoesAntesDaFala.faltou?(@conversation, cartao['token']) &&
        ENTREGA_DO_PDF.motivo_para_nao_postar(cartao, @conversation) != 'ja_saiu'
    end
  end
end
