# O atendente liga para o cliente pelo painel (#3509), na caixa WAHA da conversa. Contrato com o motor ("place" em callsFeatures) na
# Issue #3509: POST /c2y/calls com o chatId da conversa e um `ref` de idempotência; o motor responde já tocando.
#
# - O destino é sempre o chatId que a conversa usa para mensagem (Waha::ContactChatId): ninguém digita número nem
#   escolhe caixa. Grupo não liga (só 1:1).
# - Uma ligação por atendente, como no atender: com outra em curso, recusa (o painel mostra a linha "já em ligação").
# - O limite opcional da caixa (Waha::Ligacoes::Limite) é conferido aqui; o motor não tem limite.
# - Erro do motor antes de chamar o cliente: tenta mais uma vez com o mesmo ref, sem mostrar nada. O POST que estoura
#   o tempo pergunta ao motor pelo ref antes de desistir (o motor pode ter ligado).
# - Deu certo: cria o `Call` (provider waha, outgoing, quem ligou em `accepted_by_agent_id`), a linha da conversa e
#   devolve o endereço do áudio. O navegador conecta logo, com a ligação ainda tocando.
# Nada é criado quando o cliente não foi chamado: erro do POST não deixa registro.
class Waha::Ligacoes::Ligar
  EM_CURSO = %w[ringing in_progress].freeze
  GRUPO = '@g.us'.freeze

  # Por que não ligou, para o cartão dizer o que fazer. `motivo` vai na resposta da API.
  class NaoLigou < StandardError
    attr_reader :motivo

    def initialize(motivo)
      super("call not placed: #{motivo}")
      @motivo = motivo
    end
  end

  # O motor recusou por um motivo que muda o cartão (status HTTP do contrato).
  MOTIVO_DO_MOTOR = { 404 => 'sem_whatsapp', 409 => 'caixa_desconectada' }.freeze

  def initialize(conversation:, agent:, ref:, motor: nil)
    @conversa = conversation
    @agente = agent
    @ref = ref.to_s
    @motor = motor || Waha::Ligacoes::Motor.new(conversation.inbox)
  end

  def ligar
    conferir!
    ja_feita = ligacao_deste_ref
    return resposta(ja_feita) if ja_feita

    resposta(registrar(chamar_no_motor))
  end

  # Dá para mostrar o botão Ligar nesta conversa: a chave da caixa, o motor que liga e um destino 1:1.
  def self.disponivel?(conversation)
    inbox = conversation.inbox
    Waha::Ligacoes::Caixa.ligada?(inbox) && Waha::Ligacoes::TokenDoAudio.configurado? &&
      Waha::Ligacoes::Motor.new(inbox).liga? && destino_de(conversation).present?
  end

  def self.destino_de(conversation)
    chat_id = Waha::ContactChatId.primary(conversation.contact, contact_inbox: conversation.contact_inbox).to_s
    chat_id.end_with?(GRUPO) ? nil : chat_id.presence
  end

  private

  def conferir!
    raise NaoLigou, 'nao_ligou' unless self.class.disponivel?(@conversa)
    raise NaoLigou, 'em_ligacao' if outra_em_curso?
    raise NaoLigou, 'limite' if Waha::Ligacoes::Limite.new(@conversa.inbox).esgotado?
  end

  # A mesma ligação pedida de novo (toque duplo, rede que repetiu o pedido): devolve a que já existe.
  def ligacao_deste_ref
    Call.waha.outgoing.where(inbox_id: @conversa.inbox_id, accepted_by_agent_id: @agente.id, status: EM_CURSO)
        .find_by("meta ->> 'ref' = ?", @ref)
  end

  def outra_em_curso?
    Call.waha.where(accepted_by_agent_id: @agente.id, status: EM_CURSO).where("meta ->> 'ref' IS DISTINCT FROM ?", @ref).exists?
  end

  def chamar_no_motor(tentativa: 1)
    @motor.ligar(to: self.class.destino_de(@conversa), ref: @ref)
  rescue Waha::Client::Timeout
    ja_ligou || (tentativa == 1 ? chamar_no_motor(tentativa: 2) : raise(NaoLigou, 'nao_ligou'))
  rescue Waha::Client::Error => e
    motivo = MOTIVO_DO_MOTOR[e.status]
    raise NaoLigou, motivo if motivo

    Rails.logger.warn("[waha calls] ligar no motor: #{e.class} #{e.status}")
    raise NaoLigou, 'nao_ligou' unless tentativa == 1 && (e.status.nil? || e.status >= 500)

    chamar_no_motor(tentativa: 2)
  end

  # O POST estourou o tempo: o motor pode ter ligado. A consulta que também falha conta como "não ligou".
  def ja_ligou
    @motor.ligacao_pelo_ref(@ref)
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] consultar a ligação pelo ref: #{e.class} #{e.status}")
    nil
  end

  def registrar(ligacao)
    call = Call.create!(account: @conversa.account, inbox: @conversa.inbox, conversation: @conversa, contact: @conversa.contact,
                        provider: :waha, direction: :outgoing, provider_call_id: ligacao['id'].to_s, status: 'ringing',
                        accepted_by_agent_id: @agente.id,
                        meta: { 'ref' => @ref, 'initiated_at' => Time.zone.now.to_i })
    Waha::Ligacoes::LinhaDeSaida.criar!(call, @agente)
    marcar_conversa(call)
    call
  rescue ActiveRecord::RecordNotUnique
    # O motor devolveu a mesma ligação (mesmo ref) para dois pedidos ao mesmo tempo: o outro já registrou.
    Call.waha.find_by!(provider_call_id: ligacao['id'].to_s)
  end

  def marcar_conversa(call)
    atributos = { additional_attributes: (@conversa.additional_attributes || {}).merge(
      'call_status' => call.display_status, 'call_direction' => call.direction_label
    ) }
    atributos[:assignee] = @agente if @conversa.assigned_entity.nil?
    @conversa.update!(atributos)
  end

  def resposta(call)
    { call: Waha::Ligacoes::Dados.de(call), audio_url: @motor.endereco_do_audio(call.provider_call_id) }
  end
end
