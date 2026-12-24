# O que as duas voltas do agente com a resposta do seguro têm em comum: a apólice foi lida (`ResponderAoEventoDaCobertura`) e a equipe resolveu
# o que faltava (`Carteira::ComAEquipe::Responder`), as duas sobre o `ResponderAoEvento`.
#
# O AVISO, que só o modelo lê, vai no contexto do turno (#4148): no lugar da mensagem do cliente, a regra contra quem tenta mandar no agente o
# recusava, e o cliente lia a recusa. Ali fica a pergunta que ele fez em áudio, que o histórico não traz, ou só uma frase neutra.
#
# A RESPOSTA QUE NÃO RESPONDE não sai (`DesfechoDaVolta`): vira silêncio, que no turno de evento é falha.
module Autonomia::Agents::Operate::VoltaDoSeguro
  Desfecho = ::Autonomia::Agents::Operate::DesfechoDaVolta
  NO_LUGAR_DA_FALA = '(Responda agora a pergunta que ficou aberta.)'.freeze

  private

  def query
    em_audio.map { |texto| "#{::Autonomia::Agents::Operate::NoMeioDoTurno::AUDIO_TRANSCRITO}#{texto}" }.join("\n").presence || NO_LUGAR_DA_FALA
  end

  def nota = @evento.nota_do_sistema

  def contexto_do_turno_com_passagem = [super, nota].compact.join("\n\n")

  # A busca na base procura a pergunta que ficou aberta, e não a frase acima.
  def pergunta_da_busca(question) = [pergunta_aberta&.content, *em_audio].compact_blank.join("\n").presence || question

  def preparar_a_entrega
    super
    delivery.volta = Desfecho.new(desfechos_aceitos)
  end

  def motivo_do_silencio(result)
    super || (Desfecho::NAO_RESPONDEU if delivery.volta&.recusado?)
  end

  def pergunta_aberta
    @pergunta_aberta ||= @conversation.messages.incoming.find_by(id: @evento.mensagem_id)
  end

  # O que já foi transcrito no turno em que ela chegou.
  def em_audio
    @em_audio ||= pergunta_aberta ? pergunta_aberta.attachments.filter_map { |anexo| anexo.meta.to_h['transcribed_text'].presence } : []
  end
end
