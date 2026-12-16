# O "SIM" DO CLIENTE À EMISSÃO (#3967): a emissão não se desfaz, então não basta o modelo dizer que ele confirmou. Na conversa por
# texto, a última mensagem que o modelo leu precisa ser de depois da minuta, e nenhuma pode ter chegado desde então: pode ser
# "espere". Na ligação vale o que o modelo ouviu, e a ligação fica no registro; o que ele escrever no WhatsApp depois que a ferramenta
# começou também segura a emissão.
class Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente
  def initialize(delivery)
    @delivery = delivery
    @desde = origem || recebidas.maximum(:id).to_i
  end

  def depois_de?(minuta)
    return true if @delivery.na_ligacao?

    ultima_lida = [origem, *@delivery.lidas_no_turno].compact.max
    ultima_lida.present? && ultima_lida > minuta.id
  end

  # Chegou mensagem que o modelo ainda não leu? Com a leitura do turno, ela vai ao modelo na volta, e a chamada seguinte não
  # para por ela; sem a leitura, quem responde é o turno dela.
  def mensagem_nova?
    @delivery.leitura&.ler_agora
    novas = recebidas.where('id > ?', @desde).reorder(:id).pluck(:id) - @delivery.ja_avisadas
    @delivery.ja_avisadas.concat(novas & @delivery.lidas_no_turno)
    novas.any?
  end

  # -> o que fica guardado na emissão: qual mensagem, ou qual ligação, e quando.
  def registro
    { 'mensagem' => origem, 'ligacao' => @delivery.ligacao&.id, 'em' => Time.current.iso8601 }.compact
  end

  private

  def origem
    @delivery.origin_message_id.presence&.to_i
  end

  # Sem o cartão da ligação da API oficial, que não é fala do cliente.
  def recebidas
    mensagens = @delivery.conversation.messages.sem_importadas.chat.incoming
    ::Crm::Ai::Ligacoes.sem_cartoes(mensagens)
  end
end
