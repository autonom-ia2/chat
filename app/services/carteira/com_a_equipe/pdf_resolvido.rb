# O PDF de um seguro foi guardado ou conferido, na conversa ou na ficha (#4148): a pergunta que esperava por ele anda sozinha, sem depender
# de a tela avisar. nova: o seguro da renovação, que ficou com o PDF. Nunca levanta: o PDF já está guardado.
module Carteira::ComAEquipe::PdfResolvido
  EQUIPE = Carteira::ComAEquipe
  JANELA = 7.days

  module_function

  def avisar(apolice, user:, nova: nil)
    esperando(apolice).each { |conversa| resolver(conversa, apolice, user, nova) }
  end

  def esperando(apolice)
    agentes = Autonomia::Agents::Agent.where(account_id: apolice.account_id).select(:id)
    perguntas = Autonomia::Agents::AgentEvent.seguro_com_a_equipe.where(autonomia_agent_id: agentes, created_at: JANELA.ago..)
                                             .where("metadata ->> 'apolice' = ?", apolice.id.to_s)
    Conversation.where(account_id: apolice.account_id, id: perguntas.select(:conversation_id))
  end
  private_class_method :esperando

  def resolver(conversa, apolice, user, nova)
    estado = EQUIPE::Estado.new(conversa)
    return unless estado.apolice&.id == apolice.id && estado.aberta?

    EQUIPE::Resolver.new(conversa, user: user, evento: estado.registro.id).call('pronto', 'nova' => nova&.id)
  rescue StandardError => e
    # `mudou`: o PDF ainda não resolve, a pergunta é outra, ou a tela andou antes.
    Rails.logger.info("[carteira][com_a_equipe] conv=#{conversa.id} pdf_resolvido #{e.class.name}")
  end
  private_class_method :resolver
end
