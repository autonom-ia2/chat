# A gravação da ligação da API oficial que a agente de voz atendeu pela porta (#3759): o mesmo caminho da gravação do
# motor WAHA (Waha::Ligacoes::Gravacao), com a porta no lugar do motor. A porta não avisa: o painel pergunta
# (GravacoesDaPortaJob).
#
# Nunca duas gravações na mesma ligação. A que uma pessoa atendeu no painel é gravada pelo navegador dela
# (`upload_recording`), e a porta só guarda uma dessas quando a agente chegou a tentar atender e a Meta não aceitou: essa
# cópia é descartada. E a ligação que já tem um áudio na linha fica com ele.
class Whatsapp::Ligacoes::GravacaoDaPorta < Waha::Ligacoes::Gravacao
  def initialize(call:, evento:)
    super(inbox: call.inbox, evento: evento)
    @call = call
  end

  def perform
    # Ainda tocando: a agente está atendendo agora, ou a ligação é da equipe. A próxima volta já sabe.
    return if @call.ringing?
    return descartar unless da_agente?

    self.class.marcar!(@call, estado: 'a_caminho') if self.class.estado(@call).nil? && !nao_gravada?
    super
    confirmar_o_aviso if nao_gravada?
  end

  private

  def ligacao
    @call
  end

  def motor
    @motor ||= Whatsapp::Ligacoes::PortaOficial.new(@inbox)
  end

  def da_agente?
    @call.recording_enabled? && @call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA].present?
  end

  def descartar
    motor.confirmar_gravacao(@call.provider_call_id, sha_anunciado)
    Rails.logger.info("[voz] gravação da porta descartada: a agente não atendeu call=#{@call.id}")
  end

  # O aviso de "não gravada" fica na lista da porta até alguém confirmar que leu.
  def confirmar_o_aviso
    motor.confirmar_gravacao(@call.provider_call_id, nil)
  end

  def gravacao_existente(call, linha)
    linha&.attachments&.find(&:audio?)&.file || super
  end
end
