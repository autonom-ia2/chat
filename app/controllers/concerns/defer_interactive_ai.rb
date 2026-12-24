module DeferInteractiveAi
  private

  # `id`: o da mensagem, sorteado pela tela que sabe repetir (#4189). O job do pedido repetido não roda duas vezes: quem
  # começa primeiro fica com ele (`InteractiveRequest.claim`).
  def defer_interactive_ai(operation, inputs, id: nil)
    id = Crm::Ai::InteractiveRequest.create(
      account_user: Current.account_user, operation: operation, id: id,
      inputs: inputs, locale: I18n.locale.to_s, integration_token_id: current_integration_token&.id
    )
    Crm::Ai::InteractiveJob.perform_later(id)
    render json: { id: id, status: 'pending', poll_url: "/api/v1/accounts/#{Current.account.id}/ai_requests/#{id}" }, status: :accepted
  end
end
