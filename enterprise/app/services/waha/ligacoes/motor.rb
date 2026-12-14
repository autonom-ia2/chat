# O motor WAHA da caixa, para as ligações de voz (#3502): atender, recusar, desligar e o endereço do áudio. Fala com o
# motor que serve a caixa (ConversaCanal::ClienteDoMotor), não com o WAHA_API_URL padrão. Na caixa oficial com o
# WhatsApp Híbrido (#3748), a sessão auxiliar vive no motor padrão, o mesmo do envio do Híbrido (Waha::Ligacoes::Caixa).
class Waha::Ligacoes::Motor
  # A consulta do número (#3564) espera o motor mais que os 10 s que ele mesmo espera por uma sessão que não está
  # conectada antes de responder 422: assim a caixa desconectada chega como resposta, não como falta de resposta. Sem a
  # repetição do Net::HTTP (`max_retries: 0`), os 12 s não viram 24 dentro do pedido do painel.
  CONSULTA_DO_NUMERO = 12

  # O motor da ligação: o da caixa WAHA, ou a porta oficial nas caixas da API oficial (#3759), com a mesma interface.
  def self.da_ligacao(call)
    call.whatsapp? ? Whatsapp::Ligacoes::PortaOficial.new(call.inbox) : new(call.inbox)
  end

  def initialize(inbox, client: nil)
    @inbox = inbox
    @client = client
  end

  # O endereço do WhatsApp deste telefone (só dígitos), como o próprio WhatsApp devolve pela sessão da caixa (#3564):
  # o número brasileiro antigo pode estar registrado sem o nono dígito. nil: o número não tem WhatsApp. Resposta fora do
  # formato (sem objeto, ou "existe" sem endereço) não diz nada do número: InvalidResponse, como o motor que falhou.
  def endereco_do_numero(telefone)
    resposta = client.check_contact_exists(phone: telefone, session: sessao, timeout: CONSULTA_DO_NUMERO, max_retries: 0)
    raise Waha::Client::InvalidResponse, 'check-exists sem objeto' unless resposta.is_a?(Hash)
    return unless ActiveModel::Type::Boolean.new.cast(resposta['numberExists'])

    resposta['chatId'].presence&.to_s || raise(Waha::Client::InvalidResponse, 'check-exists sem chatId')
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

  # `ouvinte` (#3890): o som de quem ouve a ligação, que só sai do motor, nunca entra.
  def endereco_do_audio(call_id, ouvinte: nil)
    client.c2y_call_audio_url(Waha::Ligacoes::TokenDoAudio.emitir_para(sessao: sessao, call_id: call_id, ouvinte: ouvinte))
  end

  # O motor da caixa deixa ouvir a ligação ao vivo (anuncia "listen" em `autonomia.callsFeatures`, #3890).
  def ouve?
    Waha::EngineCapabilities.listen_calls?(Waha::Ligacoes::Caixa.motor(@inbox))
  end

  # O motor da caixa atende ligações (anuncia c2y-calls-1, Waha::EngineCapabilities.calls?).
  def atende_ligacoes?
    Waha::EngineCapabilities.calls?(Waha::Ligacoes::Caixa.motor(@inbox))
  end

  # O motor da caixa liga para o cliente (anuncia "place" em `autonomia.callsFeatures`): sem isso, o botão Ligar não aparece.
  def liga?
    Waha::EngineCapabilities.outgoing_calls?(Waha::Ligacoes::Caixa.motor(@inbox))
  end

  def sessao
    Waha::Ligacoes::Caixa.sessao(@inbox)
  end

  def client
    @client ||= Waha::Ligacoes::Caixa.waha?(@inbox) ? ConversaCanal::ClienteDoMotor.para(@inbox.channel) : Waha::Client.new
  end
end
