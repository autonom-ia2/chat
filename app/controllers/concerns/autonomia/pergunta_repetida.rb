# A mesma pergunta mandada duas vezes ao Guia é uma só (#4083). A internet caiu depois que ela saiu, a tela não soube
# se ela chegou, e a pessoa tocou em "Tentar de novo": a tela manda outra vez com o id que ela mesma sorteou.
module Autonomia::PerguntaRepetida
  extend ActiveSupport::Concern

  private

  # Só o formato de id que o banco aceita; o resto vira nil, e o servidor sorteia.
  def pedido_da_tela
    ::Autonomia::Guide::Turno.type_for_attribute(:pedido_id).cast(params[:pedido_id].to_s)
  end

  def pergunta_repetida
    ::Autonomia::Guide::Turno.de(Current.account, Current.user).find_by(pedido_id: pedido_da_tela) if pedido_da_tela
  end

  # A tela segue esperando pelo pedido que já existe. Se a primeira ida parou antes de ele abrir, ela termina aqui.
  def receber_de_novo(turno)
    return aceitar(turno.pedido_id, turno.conversa, turno.junto_de) if chegou_ao_guia?(turno)

    ::Autonomia::Guide::Turno.reabrir(turno.pedido_id)
    encaminhar(turno.pedido_id, turno.conversa, turno.conversa.historico(exceto: turno.pedido_id))
  end

  def chegou_ao_guia?(turno)
    sem_resposta = [::Autonomia::Guide::Turno::PENDENTE, ::Autonomia::Guide::Turno::FALHOU].include?(turno.status)
    !sem_resposta || ::Autonomia::Guide::Pedido.ler(turno.pedido_id, account: Current.account, user: Current.user).present?
  end

  def aceitar(pedido, conversa, junto_de)
    render json: { id: pedido, status: ::Autonomia::Guide::Pedido::PENDENTE, conversa_id: conversa.id,
                   junto_de: junto_de }.compact, status: :accepted
  end
end
