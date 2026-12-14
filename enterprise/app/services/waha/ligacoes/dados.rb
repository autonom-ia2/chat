# O que o navegador recebe de uma ligação da caixa WAHA (#3502): no toque (voice_call.incoming), ao atender, ao
# recarregar a página no meio da ligação e na ligação em curso que impede outra (#3509). A direção diz ao painel se a
# ligação foi feita pelo atendente: retomada, ela volta como feita, com as ações dela ("Tentar de novo"). `ouvintes`
# (#3890): quem está ouvindo, para o cartão de quem atende dizer "Marina está ouvindo" também depois de recarregar.
module Waha::Ligacoes::Dados
  module_function

  def de(call)
    contato = call.contact
    {
      id: call.id, call_id: call.provider_call_id, provider: 'waha', account_id: call.account_id,
      conversation_id: call.conversation_id, conversation_display_id: call.conversation.display_id,
      inbox_id: call.inbox_id, inbox_name: call.inbox.name, status: call.display_status, direction: call.direction_label,
      started_at: call.started_at&.to_i, accepted_by_agent_id: call.accepted_by_agent_id,
      caller: { name: contato&.name, phone: contato&.phone_number, avatar: contato&.avatar_url },
      **da_equipe(call)
    }.merge(Waha::Ligacoes::Espera.dados(call)).merge(promessa_da_agente(call))
  end

  # Quem passou a ligação e quem a está ouvindo (#3890).
  def da_equipe(call)
    { passada_por: call.meta.to_h['passada_por'], ouvintes: Waha::Ligacoes::Ouvintes.dados(call) }
  end

  # #3530: enquanto toca, a agente de IA que atende se ninguém atender e quando (epoch, s). C6 (#3606): com a dona da
  # conversa, o nome dela (o cartão diz "se a Marina não atender…").
  def promessa_da_agente(call)
    promessa = call.meta.to_h[Waha::Ligacoes::Ia::Decisao::PROMESSA]
    return {} unless call.status == 'ringing' && promessa

    { agente: promessa['nome'], agente_ate: promessa['ate'], agente_dona: promessa['dona'], agente_dona_id: promessa['dona_id'] }.compact
  end

  # A ligação em curso de quem recarregou a página (`ativa`), com a passagem que ele começou (#3599): sem ela, o cartão
  # voltava para "Em espera" e o "Passar a ligação para…" do falar antes ficava fora de alcance. Só aqui, só para quem
  # passou: o `de` vai também no toque, a todos que veem a conversa.
  def da_retomada(call, agent)
    de(call).merge(passagem: passagem_de_quem_passou(call, agent))
  end

  # Fases em que o cartão de quem passou mostra a passagem. No resgate (quem passou é chamado de novo) e em "conferindo"
  # (o cliente volta para ele), o cartão volta para a espera, e o aviso da passagem leva dali.
  FASES_DE_QUEM_PASSOU = %w[tocando conectando falando trocando].freeze

  def passagem_de_quem_passou(call, agent)
    passagem = Waha::Ligacoes::Passagem.de(call).to_h
    return unless passagem['de'] == agent.id && passagem['rodada'].blank? && FASES_DE_QUEM_PASSOU.include?(passagem['fase'])

    { fase: passagem['fase'], modo: passagem['modo'], desde: passagem['desde'],
      colega: passagem['aceito_nome'] || User.find_by(id: Array(passagem['para']).first)&.available_name }
  end
end
