# Chegou a hora de a agente de IA atender (#3530, Waha::Ligacoes::Ia::Decisao): confere, na hora, que a ligação ainda
# toca e que ninguém da equipe está atendendo, e pede à ponte de voz. Sem a chave de IA da própria conta, a agente não
# atende e a ligação segue tocando para a equipe: a chave da plataforma nunca é usada.
class Waha::Ligacoes::AgenteAtendeJob < ApplicationJob
  queue_as :high

  def perform(call_id, agent_id)
    call = Call.waha.find_by(id: call_id)
    agent = Autonomia::Agents::Agent.find_by(id: agent_id, account_id: call&.account_id)
    return if call.nil? || agent.nil? || call.status != 'ringing'
    return if call.meta.to_h.dig(Waha::Ligacoes::Atendimento::RESERVA, 'ate').to_i > Time.zone.now.to_i
    return unless pode_atender?(call)

    Waha::Ligacoes::Ia::Fila.pedir_atendimento(call, agent)
  end

  private

  # Sem o segredo do áudio a ponte não ouve nem fala: atender seria derrubar a ligação. Sem a chave própria, a agente
  # não atende. Nos dois casos a ligação segue tocando para a equipe.
  def pode_atender?(call)
    motivo = if !Waha::Ligacoes::TokenDoAudio.configurado? then 'áudio das ligações desligado'
             elsif Autonomia::Agents::Voz::Sessao.chave(call.account).nil? then 'sem chave própria'
             end
    return true if motivo.nil?

    Rails.logger.info("[voz] #{motivo}, não atende call=#{call.id}")
    false
  end
end
