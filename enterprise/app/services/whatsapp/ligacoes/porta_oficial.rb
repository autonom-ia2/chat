# A porta oficial (#3759): o "motor" das ligações das caixas da API oficial do WhatsApp para a agente de voz. A Meta
# manda a oferta SDP no webhook (`connect`); a porta (serviço em Go do fork waha-c2y, c2y/porta-oficial) faz a outra ponta
# do WebRTC e entrega à ponte de voz o mesmo socket de áudio do motor WAHA (c2y-calls-1). Esta classe tem a interface do
# Waha::Ligacoes::Motor que o Ia::Atendimento e a Ia::Ponte usam (aceitar, encerrar, ligacao, endereco_do_audio), então a
# ponte, as ferramentas, as falas e o fim da ligação são os mesmos das caixas WAHA.
#
# Atender: a porta responde a oferta, a Meta recebe a resposta no `pre_accept` (a mídia sobe enquanto ainda toca), e só
# com a mídia conectada vai o `accept`: o cliente não ouve a ligação atendida e muda.
#
# Erros sobem como Waha::Client::Error (Erro), o que o Ia::Atendimento já trata como "o motor falhou".
class Whatsapp::Ligacoes::PortaOficial
  include Gravacoes

  Erro = Class.new(Waha::Client::Error)
  # A Meta respondeu que não (4xx): ao contrário da falta de resposta ou do 5xx, aqui não há dúvida.
  MetaRecusou = Class.new(Erro)
  # O atender falhou com certeza de que a Meta não atendeu ninguém: antes do `accept`, ou com o `accept` recusado. O
  # Ia::Atendimento devolve a ligação à equipe sem perguntar à porta, que fora do ar não responderia, e "sem resposta"
  # faria a agente seguir numa ligação que ninguém atendeu (o cartão sumia da equipe e o cliente ficava tocando).
  NaoAtendeu = Class.new(Erro)

  URL = 'PORTA_OFICIAL_URL'.freeze
  SEGREDO_DA_API = 'PORTA_OFICIAL_API_SEGREDO'.freeze
  SEGREDO_DO_AUDIO = 'PORTA_OFICIAL_AUDIO_SEGREDO'.freeze
  SESSAO = 'PORTA_OFICIAL_SESSAO'.freeze
  SESSAO_PADRAO = 'porta-oficial'.freeze
  FLAG = 'voz_porta_oficial'.freeze
  EM_CURSO = 'in_progress'.freeze

  # A Meta derruba a ligação que não é atendida em 30 a 60 s: a agente começa a atender no máximo aos 15 s de toque e
  # tem PRAZO_PARA_ATENDER para o `accept` sair, ~30 s no pior caso.
  TETO_DO_TOQUE = 15
  # Da criação da perna até o `accept`. Menor que a reserva da agente (Waha::Ligacoes::Atendimento::RESERVA_VALE, 25 s),
  # com folga para o próprio `accept`: vencida a reserva, a equipe pode atender, e dois `accept` derrubariam a ligação.
  PRAZO_PARA_ATENDER = 15
  ESPERA_ENTRE_CONSULTAS = 0.25
  TIMEOUT = 8

  # A instalação tem a porta (endereço e os dois segredos).
  def self.configurada?
    ENV.fetch(URL, '').present? && segredo(SEGREDO_DA_API).present? && segredo(SEGREDO_DO_AUDIO).present?
  end

  # A agente pode atender esta ligação pela porta: ligação da API oficial, porta na conta, a caixa com ligações ligadas e
  # a porta no ar (SaudeDaPorta, #3759). Fora do ar, a ligação toca para a equipe.
  def self.atende?(call)
    call.whatsapp? && na_conta?(call.account) && call.inbox.channel.voice_enabled? && Whatsapp::Ligacoes::SaudeDaPorta.no_ar?
  end

  # A instalação tem a porta e a conta, a flag. A linha "Ligações" da página do agente pergunta o mesmo
  # (Autonomia::Agents::LigacoesNaTela).
  def self.na_conta?(account)
    configurada? && account.feature_enabled?(FLAG)
  end

  # #3759: com a porta fora do ar, o nome da agente que atenderia as ligações desta caixa (e que agora tocam para a
  # equipe), ou nil. Mesmas condições do Ia::Decisao#quem_atende (a agente ligada e com "Atender ligações"). A consulta
  # ao vínculo só roda com a porta fora e na caixa com ligações: no dia a dia, a resposta sai do Redis.
  def self.fora_na_caixa(inbox)
    return unless inbox.channel.try(:voice_enabled?) && na_conta?(inbox.account) && !Whatsapp::Ligacoes::SaudeDaPorta.no_ar?

    Autonomia::Agents::AgentInbox.kept.porta.where(inbox_id: inbox.id).includes(:agent).filter_map(&:agent)
                                 .find { |agente| atende_pela_porta?(agente) }&.name
  end

  def self.atende_pela_porta?(agente)
    agente.atende_cliente? && agente.atende_ligacao?
  end

  # O cliente desligou (webhook `terminate`) a ligação que a agente atende ou está atendendo: a perna sai da porta já, e
  # a ponte vê o fim na hora, em vez de esperar a porta notar a mídia parada. E o resumo sai das falas, como no WAHA
  # (Waha::Ligacoes::Status): sem isso, a ligação que o cliente desligou ficava sem resumo.
  def self.cliente_desligou(call)
    meta = call.meta.to_h
    da_agente = meta[Waha::Ligacoes::Ia::Atendimento::MARCA].present? ||
                meta.dig(Waha::Ligacoes::Atendimento::RESERVA, Waha::Ligacoes::Ia::Atendimento::MARCA).present?
    return unless da_agente

    new(call.inbox).largar(call.provider_call_id) if configurada?
    Waha::Ligacoes::Fim.pedir_o_resumo_das_falas(call)
    Whatsapp::Ligacoes::GravacoesDaPortaJob.depois_da_ligacao(call)
  end

  # O segredo vale com 32+ caracteres, como a porta exige: com um curto ela nem sobe.
  def self.segredo(nome)
    valor = ENV.fetch(nome, '')
    valor if valor.length >= Waha::Ligacoes::TokenDoAudio::MINIMO
  end

  def initialize(inbox)
    @inbox = inbox
  end

  # Cria a perna com a oferta da Meta, entrega a resposta no `pre_accept`, espera a mídia e confirma no `accept`, tudo
  # dentro de PRAZO_PARA_ATENDER. Antes do `accept`, ou com o `accept` recusado pela Meta, a perna sai e o erro é
  # NaoAtendeu. Se o `accept` fica sem resposta, a perna fica: a Meta pode ter atendido sem a resposta chegar, e o
  # Ia::Atendimento#aceitar_no_motor pergunta à porta (`ligacao`) se a mídia está de pé antes de desistir.
  def aceitar(call_id)
    limite = agora + PRAZO_PARA_ATENDER
    resposta = preparar_o_atendimento(call_id, limite)
    na_meta!(:accept_call, call_id, resposta)
    true
  rescue MetaRecusou => e
    largar(call_id)
    raise NaoAtendeu.new(e.message, motivo: e.motivo)
  end

  def recusar(call_id)
    na_meta!(:reject_call, call_id)
  end

  # A agente desligou: a Meta encerra a ligação, e a porta, a perna.
  def encerrar(call_id)
    na_meta!(:terminate_call, call_id)
  ensure
    largar(call_id)
  end

  # O cliente desligou (a Meta já sabe): só a perna sai da porta. Nunca levanta.
  def largar(call_id)
    pedir(Net::HTTP::Delete, "/pernas/#{caminho(call_id)}", aceita: [404])
  rescue Waha::Client::Error => e
    Rails.logger.warn("[voz] porta oficial não largou a perna #{e.class} status=#{e.status}")
  end

  # A ligação como a porta a vê (status no vocabulário do Call), ou nil se ela não a conhece mais.
  def ligacao(call_id, **)
    pedir(Net::HTTP::Get, "/pernas/#{caminho(call_id)}", aceita: [404])
  end

  # `ouvinte` (#3890): o som de quem ouve a ligação da agente, que só sai da porta. A porta deixa ouvir quando anuncia
  # "listen" (Whatsapp::Ligacoes::SaudeDaPorta.ouve?).
  def endereco_do_audio(call_id, ouvinte: nil)
    segredo = self.class.segredo(SEGREDO_DO_AUDIO)
    token = Waha::Ligacoes::TokenDoAudio.emitir_para(sessao: sessao, call_id: call_id, ouvinte: ouvinte, segredo: segredo)
    uri = URI.parse(ENV.fetch(URL))
    URI::Generic.build(scheme: uri.scheme == 'https' ? 'wss' : 'ws', host: uri.host, port: uri.port,
                       path: "#{uri.path.to_s.chomp('/')}/audio", query: URI.encode_www_form(token: token)).to_s
  end

  def sessao
    ENV.fetch(SESSAO, '').presence || SESSAO_PADRAO
  end

  # O batimento (SaudeDaPortaJob): o que a porta diz de si. A falha dele conta como uma (SaudeDaPorta#bateu!), e não
  # derruba a porta na hora como a de uma ligação.
  def saude
    @fora_da_ligacao = true
    pedir(Net::HTTP::Get, '/saude', prazo: Whatsapp::Ligacoes::SaudeDaPorta::PRAZO)
  end

  private

  def preparar_o_atendimento(call_id, limite)
    resposta = criar_perna(call_id, limite)
    na_meta!(:pre_accept_call, call_id, resposta)
    esperar_a_midia(call_id, limite)
    resposta
  rescue Waha::Client::Error => e
    # A porta que acabou de cair não larga nada: o DELETE seria mais um prazo inteiro, com a ligação esperando a equipe.
    largar(call_id) if Whatsapp::Ligacoes::SaudeDaPorta.no_ar?
    raise NaoAtendeu.new(e.message, status: e.status, motivo: e.motivo)
  end

  def agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # O que sobra do prazo para um pedido à porta, nunca mais que TIMEOUT.
  def resta(limite)
    (limite - agora).clamp(0.5, TIMEOUT)
  end

  def criar_perna(call_id, limite)
    call = Call.whatsapp.find_by(inbox_id: @inbox.id, provider_call_id: call_id)
    oferta = call&.meta.to_h['sdp_offer']
    raise Erro.new('ligação sem oferta da Meta', motivo: 'sem_oferta') if oferta.blank?

    # A chave "Gravar as ligações" da caixa vale também para a ligação da agente.
    corpo = { id: call_id, oferta: oferta, gravar: call.recording_enabled? }
    resposta = pedir(Net::HTTP::Post, '/pernas', corpo: corpo, prazo: resta(limite)).to_h['resposta']
    raise Erro.new('porta sem resposta SDP', motivo: 'sem_resposta') if resposta.blank?

    resposta
  end

  def esperar_a_midia(call_id, limite)
    loop do
      status = pedir(Net::HTTP::Get, "/pernas/#{caminho(call_id)}", aceita: [404], prazo: resta(limite)).to_h['status']
      return if status == EM_CURSO
      raise Erro.new("perna #{status || 'sumiu'}", motivo: 'midia') unless status == 'ringing'
      raise Erro.new('a mídia não conectou no prazo', motivo: 'midia') if agora > limite

      sleep ESPERA_ENTRE_CONSULTAS
    end
  end

  def na_meta!(acao, call_id, *)
    servico = @inbox.channel.provider_service
    return true if servico.public_send(acao, call_id, *)

    status = servico.ultimo_status_da_meta.to_i
    raise (status.between?(400, 499) ? MetaRecusou : Erro).new("Meta recusou #{acao}", status: status, motivo: acao.to_s)
  rescue Erro
    raise
  rescue StandardError => e
    raise Erro.new("Meta #{acao}: #{e.class}", motivo: acao.to_s)
  end

  def caminho(call_id)
    ERB::Util.url_encode(call_id.to_s)
  end

  # nil quando a porta respondeu um dos códigos de `aceita` (404: ela não conhece a perna).
  def pedir(classe, caminho, corpo: nil, aceita: [], prazo: TIMEOUT)
    ler(conversar(caminho, prazo) { |http, uri| http.request(montar(classe, uri, corpo)) }, aceita)
  end

  def conversar(caminho, prazo = TIMEOUT)
    uri = URI.parse("#{ENV.fetch(URL).chomp('/')}#{caminho}")
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: prazo, read_timeout: prazo,
                                        max_retries: 0) { |http| yield(http, uri) }
  rescue Net::OpenTimeout, Net::ReadTimeout => e
    # Só o prazo cheio prova a porta parada: perto do fim do PRAZO_PARA_ATENDER, o que resta pode ser meio segundo.
    porta_falhou!('timeout') if prazo >= TIMEOUT
    raise Waha::Client::Timeout, "porta oficial: #{e.class}"
  rescue IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError => e
    porta_falhou!(e.class.name.demodulize.underscore)
    raise Erro, "porta oficial: #{e.class}"
  end

  def montar(classe, uri, corpo)
    pedido = classe.new(uri)
    pedido['Authorization'] = "Bearer #{self.class.segredo(SEGREDO_DA_API)}"
    return pedido unless corpo

    pedido['Content-Type'] = 'application/json'
    pedido.body = corpo.to_json
    pedido
  end

  # A porta não respondeu, ou respondeu com erro dela (5xx), numa ligação: fora na hora (SaudeDaPorta#caiu!). A Meta que
  # recusa (`na_meta!`) e a perna que a porta não conhece (404) não contam.
  def porta_falhou!(motivo)
    Whatsapp::Ligacoes::SaudeDaPorta.caiu!(motivo) unless @fora_da_ligacao
  end

  def ler(resposta, aceita)
    codigo = resposta.code.to_i
    return if aceita.include?(codigo)

    corpo = json(resposta.body)
    porta_falhou!("http_#{codigo}") if codigo >= 500
    raise Erro.new("porta oficial #{codigo}", status: codigo, motivo: corpo.is_a?(Hash) ? corpo['erro'] : nil) unless resposta.is_a?(Net::HTTPSuccess)
    raise Erro.new('porta oficial: resposta não é JSON', status: codigo) unless corpo.is_a?(Hash)

    corpo
  end

  def json(texto)
    JSON.parse(texto.to_s)
  rescue JSON::ParserError
    nil
  end
end
