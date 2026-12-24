module DeferInteractiveAi
  private

  # `tela`: só na tela que sabe mandar a mesma mensagem outra vez (`Crm::Ai::PedidoDaTela`, #4189).
  def defer_interactive_ai(operation, inputs, tela: nil)
    id = Crm::Ai::InteractiveRequest.create(
      account_user: Current.account_user, operation: operation,
      inputs: inputs, locale: I18n.locale.to_s, integration_token_id: current_integration_token&.id
    )
    return enfileirar_da_tela(tela, id) if tela

    Crm::Ai::InteractiveJob.perform_later(id)
    aceitar_pedido(id)
  end

  def aceitar_pedido(id)
    render json: { id: id, status: 'pending', poll_url: "/api/v1/accounts/#{Current.account.id}/ai_requests/#{id}" }, status: :accepted
  end

  # Dois envios da mesma mensagem no mesmo instante: só um vai para a fila, e os dois recebem o mesmo pedido. A fila
  # recusou: o pedido sai, e a tela manda a mensagem de novo.
  def enfileirar_da_tela(tela, id)
    unless tela.guardar(id)
      Crm::Ai::InteractiveRequest.descartar(id)
      vencedor = tela.atual
      return vencedor ? aceitar_pedido(vencedor) : head(:service_unavailable)
    end

    begin
      raise ActiveJob::EnqueueError, 'fora_da_fila' unless Crm::Ai::InteractiveJob.perform_later(id)
    rescue StandardError => e
      Rails.logger.error("[crm][ai][interactive] fora da fila request=#{id} error=#{e.class.name}")
      tela.soltar(id)
      return head(:service_unavailable)
    end
    aceitar_pedido(id)
  end
end
