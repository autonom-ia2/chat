# Duas coisas que mudam a pergunta sobre o seguro que está com a equipe (#4148, Carteira::ComAEquipe) sem ninguém tocar na faixa: o cliente
# que volta a escrever depois das 24 horas, com a pergunta já resolvida, e a resposta do agente que o canal não entregou.
#
# Erro aqui não pode derrubar os outros ouvintes da mensagem: vai ao rastreador.
class Carteira::ComAEquipeListener < BaseListener
  EQUIPE = Carteira::ComAEquipe

  def message_created(event)
    com_o_ultimo(event) do |mensagem, ultimo|
      next nao_saiu(mensagem, ultimo) if mensagem.outgoing?

      # A espera deixa a rajada dele chegar inteira.
      Carteira::ComAEquipeJob.set(wait: EQUIPE::Andar::ESPERA).perform_later(ultimo.id) if ultimo.metadata['passo'] == EQUIPE::ESPERANDO
    end
  end

  def message_updated(event)
    com_o_ultimo(event) { |mensagem, ultimo| nao_saiu(mensagem, ultimo) } if event.data[:message]&.outgoing?
  end

  private

  def com_o_ultimo(event)
    mensagem = event.data[:message]
    return unless interessa?(mensagem)

    ultimo = EQUIPE.ultimo(mensagem.conversation)
    yield mensagem, ultimo if ultimo
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: mensagem&.account).capture_exception
  end

  # Barato: a mensagem do cliente, ou a do agente que falhou, numa conta com a carteira.
  def interessa?(mensagem)
    return false if mensagem.nil? || mensagem.private?
    return false unless mensagem.incoming? || (mensagem.outgoing? && mensagem.failed? && mensagem.sender_type == 'AgentBot')

    Carteira::Acesso.liberada?(mensagem.account)
  end

  def nao_saiu(mensagem, ultimo) = EQUIPE::Andar.new(ultimo).nao_saiu(mensagem)
end
