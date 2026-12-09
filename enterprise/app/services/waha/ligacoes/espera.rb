# Espera com música (#3512, motor com `callsFeatures: ["hold"]`): quem está com a ligação põe o cliente na música e tira de lá. O botão
# só aparece com o motor que anuncia a espera (`disponivel?`). A espera só vale depois do 200 do motor: falhou, o cartão
# continua em ligação e diz que o cliente ainda ouve a pessoa.
#
# Tirar da espera com uma passagem em andamento é cancelar a passagem (o `resume` do motor fecha o lado extra).
#
# Pôr em espera e voltar para o cliente são pedidos da tela: esperam o motor no máximo o limite da tela (3 s, sem repetir,
# #3599), para não prender uma linha do servidor web. Sem resposta, o cartão diz que o cliente ainda ouve a pessoa e deixa
# tentar de novo; se o motor fez mesmo assim, o aviso dele acerta o cartão (acertar!).
class Waha::Ligacoes::Espera
  TELA = Waha::Client::LIMITE_DA_TELA
  # Quem passou ainda está no áudio? Consulta feita num job, curta e sem repetir: motor sem resposta conta como fora.
  CONSULTA_DO_RESGATE = { timeout: 5, max_retries: 0 }.freeze
  # Em `meta`: desde quando (unix s) o cliente está na música.
  CHAVE = 'em_espera_desde'.freeze
  # Em `meta`: quando (unix s, com fração) o painel mudou a espera pela última vez. Uma consulta ao motor feita antes
  # disso ficou velha e não grava nada (acertar!).
  MUDOU = 'espera_mudou_em'.freeze
  # A troca sem o colega conectado como lado extra: o motor responde 409 `no_side` e nada muda.
  SemLado = Class.new(Voice::CallErrors::CallFailed)
  # O `error` do 409 do motor: só `no_side` é a falta do lado extra; `call_ended` é a ligação que acabou.
  SEM_LADO = 'no_side'.freeze
  ACABOU = 'call_ended'.freeze

  def initialize(call:, agent: nil, motor: nil)
    @call = call
    @agent = agent
    @motor = motor || Waha::Ligacoes::Motor.new(call.inbox)
  end

  # O que o cartão precisa saber da espera, junto dos dados da ligação (Waha::Ligacoes::Dados).
  def self.dados(call)
    espera = new(call: call)
    { espera: espera.disponivel?, em_espera_desde: call.meta.to_h[CHAVE], espera_mudou_em: call.meta.to_h[MUDOU],
      pode_passar: espera.disponivel? && call.inbox.inbox_members.count > 1 }
  end

  def disponivel?
    Waha::EngineCapabilities.hold_calls?(Waha::EngineCapabilities.engine_for(@call.inbox.channel.webhook_url))
  end

  def segurar
    conferir_dono!
    no_motor { |client, sessao| client.c2y_call_hold(session: sessao, call_id: @call.provider_call_id, **TELA) }
    @call.with_lock do
      next if @call.terminal?

      meta = @call.meta.to_h
      @call.update!(meta: meta.merge(CHAVE => meta[CHAVE] || Time.zone.now.to_i, MUDOU => Time.zone.now.to_f))
    end
  end

  def retomar
    conferir_dono!
    # Cancelar a passagem fala com o motor fora do pedido da tela (#3599): 409 passagem_mudou, e o aviso da passagem
    # leva o cartão (a ligação, lida agora, ainda está em espera).
    raise Waha::Ligacoes::Passagem::Mudou, 'cancel queued' if Waha::Ligacoes::PedidoDaPassagemJob.pedir(@call, @agent, 'cancelar')

    tirar_da_espera!(**TELA)
  end

  # Sem conferir quem pede: a passagem que acabou devolve o cliente a quem passou (num job, sem `limite`).
  def tirar_da_espera!(**limite)
    no_motor { |client, sessao| client.c2y_call_resume(session: sessao, call_id: @call.provider_call_id, **limite) }
    limpar!
  end

  # O lado extra (o colega) vira o principal e a espera acaba, num passo só. Sem o lado extra conectado, o motor responde
  # 409 e nada muda: SemLado.
  def trocar!
    no_motor { |client, sessao| client.c2y_call_handover(session: sessao, call_id: @call.provider_call_id) }
    limpar!
  end

  def endereco_do_lado
    token = Waha::Ligacoes::TokenDoAudio.emitir(sessao: @motor.sessao, call_id: @call.provider_call_id,
                                                lado: Waha::Ligacoes::TokenDoAudio::LADO_EXTRA)
    @motor.client.c2y_call_audio_url(token)
  end

  # O principal (quem passou) está no áudio: o motor diz `audioAttached: true` (o socket principal, r=main; contrato
  # v1.1). Campo ausente ou motor sem resposta contam como fora: o resgate toca de novo para quem passou, e ele volta.
  # Consulta curta (#3599): motor sem resposta em 5 s já conta como fora, em vez de o cliente esperar a música por 40 s.
  def principal_no_audio?
    agora_no_motor(**CONSULTA_DO_RESGATE)['audioAttached'] == true
  end

  # O lado extra (o colega) existe no motor: `sideAttached: true`. O socket do navegador abrir não basta: o lado só
  # entra no motor depois. Motor sem resposta conta como fora.
  def lado_no_motor?(**limite)
    agora_no_motor(**limite)['sideAttached'] == true
  end

  # A ligação como o motor a vê agora ({} sem resposta ou sem a ligação).
  def agora_no_motor(**limite)
    @motor.ligacao(@call.provider_call_id, **limite).to_h
  rescue Waha::Client::Error
    {}
  end

  # A espera que o motor diz agora (`onHold`, `heldAt` em unix s, consultado em `consultado_em`), quando o painel
  # ficou diferente: a resposta do hold ou do resume se perdeu com o motor tendo feito. Grava e avisa quem está com a
  # ligação. Com uma passagem em andamento, quem cuida da espera é ela.
  def acertar!(no_motor, consultado_em:)
    desde = no_motor['onHold'] == true ? (no_motor['heldAt'] || Time.zone.now.to_i) : nil
    avisar_espera(desde) if gravar_espera(desde, consultado_em)
  end

  # Quem está com a ligação recebe a espera do painel (o cartão acerta se a resposta HTTP se perdeu no caminho). `mudou_em`
  # deixa o cartão descartar um aviso feito com a ligação lida antes de uma mudança que ele já conhece.
  def avisar_espera(desde = @call.meta.to_h[CHAVE])
    dados = { em_espera_desde: desde, mudou_em: @call.meta.to_h[MUDOU] }
    Waha::Ligacoes::AvisoDaPassagem.new(@call).para([@call.accepted_by_agent_id], 'espera', **dados)
  end

  private

  # false quando nada muda: a ligação acabou, uma passagem cuida da espera, o painel mudou a espera depois da consulta
  # ao motor, ou o painel já diz o mesmo que o motor.
  def gravar_espera(desde, consultado_em)
    @call.with_lock do
      meta = @call.meta.to_h
      next false if @call.terminal? || Waha::Ligacoes::Passagem.em_andamento?(@call) || meta[MUDOU].to_f > consultado_em
      next false if meta.key?(CHAVE) == desde.present?

      @call.update!(meta: (desde ? meta.merge(CHAVE => desde) : meta.except(CHAVE)).merge(MUDOU => Time.zone.now.to_f))
    end
  end

  def conferir_dono!
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' unless @call.in_progress?
    raise Voice::CallErrors::AlreadyAccepted, 'Call is with another agent' unless @call.accepted_by_agent_id == @agent&.id
    raise Voice::CallErrors::CallFailed, 'Engine without hold' unless disponivel?
  end

  def limpar!
    @call.with_lock { @call.update!(meta: @call.meta.to_h.except(CHAVE).merge(MUDOU => Time.zone.now.to_f)) }
  end

  def no_motor
    yield @motor.client, @motor.sessao
  rescue Waha::Client::NotFound
    @call.with_lock { Waha::Ligacoes::Fim.sumiu!(@call) unless @call.terminal? }
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended'
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha calls] espera no motor: #{e.class} #{e.status} #{e.motivo}")
    raise SemLado, 'No side attached' if e.motivo == SEM_LADO
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' if e.motivo == ACABOU

    raise Voice::CallErrors::CallFailed, 'Engine refused the hold action'
  rescue SystemCallError, IOError => e
    # A conexão cortada no meio de um POST sem o limite da tela chega crua do cliente: é o motor que não respondeu.
    Rails.logger.error("[waha calls] espera no motor sem resposta: #{e.class}")
    raise Voice::CallErrors::CallFailed, 'Engine did not answer the hold action'
  end
end
