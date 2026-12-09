# O motor WAHA da caixa, para as ligações de voz (#3502): atender, recusar, desligar e o endereço do áudio. Fala com o
# motor que serve a caixa (ConversaCanal::ClienteDoMotor), não com o WAHA_API_URL padrão.
class Waha::Ligacoes::Motor
  def initialize(inbox, client: nil)
    @inbox = inbox
    @client = client
  end

  # Liga para o chatId da conversa (#3509). Devolve a ligação como o motor a vê (`id`, `status`, `ref`).
  def ligar(to:, ref:)
    client.c2y_call_place(session: sessao, to: to, ref: ref)
  end

  # A ligação feita com este ref, para o POST que estourou o tempo (o motor guarda as ligações por 2 min).
  def ligacao_pelo_ref(ref)
    Array(client.c2y_calls(session: sessao)).find { |ligacao| ligacao['ref'].to_s == ref.to_s }
  end

  def aceitar(call_id)
    client.c2y_call_accept(session: sessao, call_id: call_id)
  end

  def recusar(call_id)
    client.c2y_call_reject(session: sessao, call_id: call_id)
  end

  def encerrar(call_id)
    client.c2y_call_end(session: sessao, call_id: call_id)
  end

  # A ligação como o motor a vê agora (status no vocabulário do Call), ou nil se ele não a conhece mais. Dentro de um
  # pedido de tela, `limite` é o Waha::Client::LIMITE_DA_TELA.
  def ligacao(call_id, **limite)
    Array(client.c2y_calls(session: sessao, **limite)).find { |ligacao| ligacao['id'].to_s == call_id.to_s }
  end

  # A gravação da ligação (#3508) escrita em `destino`; devolve o sha256 anunciado pelo motor.
  def gravacao(call_id, destino)
    client.c2y_call_recording(session: sessao, call_id: call_id, destino: destino)
  end

  def confirmar_gravacao(call_id, sha256)
    client.c2y_call_recording_confirm(session: sessao, call_id: call_id, sha256: sha256)
  end

  def endereco_do_audio(call_id)
    client.c2y_call_audio_url(Waha::Ligacoes::TokenDoAudio.emitir(sessao: sessao, call_id: call_id))
  end

  # O motor da caixa atende ligações (anuncia c2y-calls-1, Waha::EngineCapabilities.calls?).
  def atende_ligacoes?
    Waha::EngineCapabilities.calls?(Waha::EngineCapabilities.engine_for(@inbox.channel.webhook_url))
  end

  # O motor da caixa liga para o cliente (anuncia "place" em `autonomia.callsFeatures`): sem isso, o botão Ligar não aparece.
  def liga?
    Waha::EngineCapabilities.outgoing_calls?(Waha::EngineCapabilities.engine_for(@inbox.channel.webhook_url))
  end

  def sessao
    @inbox.channel.additional_attributes.to_h['session'].to_s
  end

  def client
    @client ||= ConversaCanal::ClienteDoMotor.para(@inbox.channel)
  end
end
