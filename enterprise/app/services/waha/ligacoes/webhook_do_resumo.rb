# O webhook "Resumo da ligação pronto" (#3637, item 4; decisão do Rodrigo em 10/12/2026): o evento `call_summary_ready`,
# opcional, só para o webhook que a própria conta configurou e marcou na tela. Os outros caminhos de webhook (a caixa
# API, os robôs do AgentBot/n8n, os eventos do CRM e o Slack) não recebem nada da ligação.
#
# O que vai: a conversa, a caixa, a direção, quem atendeu, a duração e o resumo (o que o cliente quis e o combinado). O
# contato vai só pelo id; o nome e o telefone, só com o "incluir dados do contato" do webhook (`include_contact_pii`),
# igual aos eventos do CRM. Não vão as falas, a transcrição nem a gravação: são a conversa palavra por palavra (pode ter
# CPF, cartão, dado de saúde), e o resumo basta para a integração agir. Quem precisa do texto inteiro lê pela API da
# conta (`GET calls/:id`, com o token).
#
# Dispara pelo evento de domínio "ligação encerrada com resumo" (Call::Eventos, item 2 da #3637): uma vez por ligação.
module Waha::Ligacoes::WebhookDoResumo
  EVENTO = 'call_summary_ready'.freeze
  AGENTE = Autonomia::Agents::LinhaDoTempo::AGENTE
  NO_CELULAR = Autonomia::Agents::LinhaDoTempo::NO_CELULAR

  module_function

  def entregar(call)
    account = call.account
    return unless account.api_and_webhooks_enabled?

    account.webhooks.account_type.each do |webhook|
      next unless webhook.subscriptions.to_a.include?(EVENTO)

      WebhookJob.perform_later(webhook.url, payload(call, include_contact_pii: webhook.include_contact_pii),
                               :account_webhook, secret: webhook.secret, delivery_id: SecureRandom.uuid)
    end
  end

  def payload(call, include_contact_pii:)
    resumo = Waha::Ligacoes::Leitura.resumo_pronto(call)
    {
      event: EVENTO,
      account: call.account.webhook_data,
      inbox: call.inbox.webhook_data,
      conversation: { id: call.conversation.display_id },
      contact: contato(call.contact, include_contact_pii),
      call: {
        id: call.id,
        direction: call.direction_label,
        status: call.status,
        started_at: call.started_at&.iso8601,
        duration_seconds: Waha::Ligacoes::Leitura.duracao(call.message, call),
        answered_by: atendentes(call),
        summary: resumo_do_payload(resumo)
      }
    }
  end

  def contato(contact, include_contact_pii)
    return if contact.nil?
    return { id: contact.id } unless include_contact_pii

    { id: contact.id, name: contact.name, phone_number: contact.phone_number }
  end

  # Quem falou com o cliente, na ordem: a agente de IA, a pessoa da equipe (a que assumiu a ligação da agente), ou o
  # celular da empresa. Vazio quando ninguém atendeu. Mesma régua da memória dos agentes (LinhaDoTempo.conversou?).
  def atendentes(call)
    return [{ type: 'phone' }] if call.end_reason == NO_CELULAR
    return [] unless Autonomia::Agents::LinhaDoTempo.conversou?(call)

    [agente_de_ia(call), pessoa(call)].compact
  end

  def agente_de_ia(call)
    id = call.meta.to_h[AGENTE].presence&.to_i
    return if id.nil?

    agente = Autonomia::Agents::Agent.find_by(account_id: call.account_id, id: id)
    { type: 'ai_agent', id: id, name: agente&.name }
  end

  def pessoa(call)
    user = call.accepted_by_agent
    { type: 'user', id: user.id, name: user.name } if user
  end

  # #3748 (B2): na ligação feita pela empresa, o resumo diz por que a empresa ligou. Vai em `reason`, e `wanted` (o que
  # o cliente quis) fica vazio: quem integra não lê o nosso motivo como pedido do cliente.
  def resumo_do_payload(resumo)
    return { wanted: nil, reason: resumo['quis'], agreed: resumo['combinado'] } if resumo['motivo']

    { wanted: resumo['quis'], agreed: resumo['combinado'] }
  end
end
