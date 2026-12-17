# O "SIM" DO CLIENTE À EMISSÃO (#3967): a emissão não se desfaz, então não basta o modelo dizer que ele confirmou. Na conversa por
# texto, a última mensagem que o modelo leu precisa ser de depois da minuta, e nenhuma pode ter chegado desde então: pode ser
# "espere". Na ligação vale o que o modelo ouviu, e a ligação fica no registro; o que ele escrever no WhatsApp depois que a ferramenta
# começou também segura a emissão.
class Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente
  # O canal aceita o PDF segundos depois de a mensagem nascer, e o "sim" escrito nesse meio-tempo é de quem ainda não o viu.
  CHEGADA = 10.seconds

  def initialize(delivery)
    @delivery = delivery
    @desde = origem || ultima_mensagem
  end

  # `marcos`: as mensagens que o "sim" precisa ter vindo depois.
  def depois_de?(*marcos)
    @delivery.na_ligacao? || ultima_lida.to_i > marcos.max
  end

  # O "sim" veio depois de a minuta ter tempo de chegar? Vale para todas as que o modelo leu juntas: com "sim" e "obrigado", o
  # aceite é o da primeira.
  def depois_de_chegar?(minuta)
    @delivery.na_ligacao? || rajada(minuta).none? { |mensagem| mensagem.created_at < minuta.created_at + CHEGADA }
  end

  def ultima_mensagem
    recebidas.maximum(:id).to_i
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
    { 'mensagem' => ultima_lida, 'ligacao' => @delivery.ligacao&.id, 'em' => Time.current.iso8601 }.compact
  end

  private

  def ultima_lida
    [origem, *@delivery.lidas_no_turno].compact.max
  end

  # As mensagens do cliente depois da minuta, pela mesma regra com que o turno as junta para o modelo.
  def rajada(minuta)
    trocadas = @delivery.conversation.messages.sem_importadas.where(private: false, message_type: %i[incoming outgoing],
                                                                    id: (minuta.id + 1)..ultima_lida)
    ::Autonomia::Agents::Operate::RajadaDoCliente.mensagens(::Crm::Ai::Ligacoes.sem_cartoes(trocadas).reorder(:id).to_a)
  end

  def origem
    @delivery.origin_message_id.presence&.to_i
  end

  # Sem o cartão da ligação da API oficial, que não é fala do cliente.
  def recebidas
    mensagens = @delivery.conversation.messages.sem_importadas.chat.incoming
    ::Crm::Ai::Ligacoes.sem_cartoes(mensagens)
  end
end
