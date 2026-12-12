# Chegou a hora de a agente de IA atender (#3530, Waha::Ligacoes::Ia::Decisao): confere, na hora, que a ligação ainda
# toca e que ninguém da equipe está atendendo, e pede à ponte de voz. Sem a chave de IA da própria conta, a agente não
# atende e a ligação segue tocando para a equipe: a chave da plataforma nunca é usada; a linha da ligação na conversa
# diz por que ela não atendeu. A agente é pedida uma vez por ligação: "Passar para Bia" no cartão e a hora marcada não
# abrem duas sessões na OpenAI.
#
# E1 (#3606): "Vou atender no celular" segura a agente (Decisao#segurar!). Na hora marcada, se a marca ainda vale, o job
# volta para a fila na nova hora em vez de atender. "Passar para Bia" (`agora`) não espera: a pessoa escolheu a agente.
class Waha::Ligacoes::AgenteAtendeJob < ApplicationJob
  queue_as :high

  PEDIDA = 'agente_ia_pedida'.freeze

  def perform(call_id, agent_id, agora: false)
    call = Call.da_agente_de_voz.find_by(id: call_id)
    agent = Autonomia::Agents::Agent.find_by(id: agent_id, account_id: call&.account_id)
    return unless ainda_e_dela?(call, agent) && audio_ligado?(call)
    return esperar(call, agent) if !agora && segurada?(call)
    return sem_chave(call, agent) if Autonomia::Agents::Voz::Sessao.chave(call.account).nil?

    pedir(call, agent, agora)
  end

  private

  def pedir(call, agent, agora)
    vez = primeira_vez?(call, agora)
    return esperar(call, agent) if vez == :segurada
    return unless vez

    begin
      Waha::Ligacoes::Ia::Fila.pedir_atendimento(call, agent)
    rescue StandardError
      call.with_lock { call.update!(meta: call.meta.except(PEDIDA)) }
      raise
    end
  end

  # A ligação ainda toca, é da conta da agente e ninguém da equipe a reservou.
  def ainda_e_dela?(call, agent)
    return false if call.nil? || agent.nil? || call.status != 'ringing'

    call.meta.to_h.dig(Waha::Ligacoes::Atendimento::RESERVA, 'ate').to_i <= Time.zone.now.to_i
  end

  def segurada?(call)
    call.meta.to_h.dig(Waha::Ligacoes::Ia::Decisao::SEGURA, 'ate').to_i > Time.zone.now.to_i
  end

  def esperar(call, agent)
    ate = call.meta.to_h.dig(Waha::Ligacoes::Ia::Decisao::SEGURA, 'ate').to_i
    self.class.set(wait_until: Time.zone.at(ate)).perform_later(call.id, agent.id)
  end

  def sem_chave(call, agent)
    Rails.logger.info("[voz] sem chave própria, não atende call=#{call.id}")
    Waha::Ligacoes::Ia::Ligacao.contar_que_nao_atendeu(call, agent, Autonomia::Agents::Voz::Parada::SEM_CHAVE)
  end

  # Sob a trava, a marca de "segurada" de novo: o `segurar!` que chegou depois da primeira conferência vale (ele também
  # confere PEDIDA sob a trava, então um dos dois sempre vê o outro).
  def primeira_vez?(call, agora)
    call.with_lock do
      next false if call.meta.to_h[PEDIDA]
      next :segurada if !agora && segurada?(call)

      call.update!(meta: (call.meta || {}).merge(PEDIDA => true))
    end
  end

  # Sem o segredo do áudio a ponte não ouve nem fala: atender seria derrubar a ligação. A ligação segue tocando para a
  # equipe (problema da instalação, não da conta: nada a mostrar ao cliente da conta).
  def audio_ligado?(call)
    return true if call.whatsapp? ? Whatsapp::Ligacoes::PortaOficial.configurada? : Waha::Ligacoes::TokenDoAudio.configurado?

    Rails.logger.info("[voz] áudio das ligações desligado, não atende call=#{call.id}")
    false
  end
end
