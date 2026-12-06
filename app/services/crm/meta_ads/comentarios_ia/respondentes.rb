# Cuidar dos comentários (#3306): onde e quem responde, para o passo em que o dono escolhe e para a tela do cuidado ligado.
#
# - `modes`: onde responde hoje, [] antes de ligar.
# - `responders`: por rede do post ou anúncio, quem responde hoje pela regra da Porta (o escolhido do cuidado ou o agente da
#   caixa) e por que não responde (`motivo`, nil quando responde); e `direct`, o agente que atende o privado daquela caixa,
#   que segue a conversa quando o escolhido não é ele.
# - `agents`: os agentes da conta que o dono pode escolher, os que responderiam agora. `atende_direct`: se o agente atende o
#   privado de alguma caixa deste post ou anúncio.
class Crm::MetaAds::ComentariosIa::Respondentes
  PORTA = Crm::MetaAds::ComentariosIa::Porta

  def initialize(care:, fonte:)
    @care = care
    @fonte = fonte
  end

  def no_painel
    { modes: @care.persisted? ? @care.modes : [],
      responders: redes.map { |network, inbox| da_rede(network, inbox) }, agents: agentes.map { |agente| ficha(agente) } }
  end

  private

  def da_rede(network, inbox)
    porta = PORTA.new(care: @care, inbox: inbox)
    direto = do_direct(inbox)
    { network: network, caixa: inbox&.name, motivo: porta.motivo, escolhido: porta.escolhido?,
      agente: porta.agente && ficha(porta.agente, atende_direct: porta.agente == direto).merge(lugares: lugares(porta.agente)),
      direct: direto && { id: direto.id, name: direto.name } }
  end

  def ficha(agente, atende_direct: diretos.include?(agente))
    { id: agente.id, name: agente.name, atende_direct: atende_direct, so_comentarios: agente.so_comentarios? }
  end

  # #3442: em quantos posts e anúncios o agente só de comentários responde; o que muda nele vale em todos.
  def lugares(agente)
    agente.so_comentarios? ? agente.cuidados_de_comentarios.size : 0
  end

  def redes
    @redes ||= @fonte.redes.transform_values { |rede| Inbox.find_by(id: rede[:inbox_id], account_id: @care.account_id) }
  end

  def diretos
    @diretos ||= redes.values.filter_map { |inbox| do_direct(inbox) }
  end

  # O agente da caixa que fala com o cliente agora; a Lia também atende o privado, só não responde em comentário.
  def do_direct(inbox)
    agente = Autonomia::Agents::QuemResponde.porta_da_caixa(inbox)&.agent
    agente if agente&.atende_cliente?
  end

  def agentes
    return [] unless Autonomia::Agents::Config.enabled?(@care.account)

    Autonomia::Agents::Agent.kept.where(account_id: @care.account_id).order(:name, :id)
                            .select { |agente| agente.pode_responder_comentarios? && PORTA.motivo_do(agente).nil? }
  end
end
