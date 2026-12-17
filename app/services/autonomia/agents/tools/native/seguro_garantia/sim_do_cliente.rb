# O "SIM" DO CLIENTE À EMISSÃO (#3967): a emissão não se desfaz, então não basta o modelo dizer que ele confirmou. Na conversa por
# texto, a última mensagem que o modelo leu precisa ser de depois da minuta, e nenhuma pode ter chegado desde então: pode ser
# "espere". Na ligação vale o que o modelo ouviu, e a ligação fica no registro; o que ele escrever no WhatsApp depois que a ferramenta
# começou também segura a emissão.
class Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente
  # O canal aceita o PDF segundos depois de a mensagem nascer, e o "sim" escrito nesse meio-tempo é de quem ainda não o viu.
  CHEGADA = 10.seconds
  SAEM_SOZINHOS = [Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta::CHAVE,
                   Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDosDocumentos::CHAVE].freeze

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

  # -> onde a conversa está agora (#3984): a mensagem mais nova dela e, na ligação, quantas falas já foram gravadas. A pergunta que o
  # agente vai fazer vem depois disto.
  def marco
    { 'mensagem' => @delivery.conversation.messages.maximum(:id).to_i, 'falas' => falas&.size }.compact
  end

  # O cliente respondeu à pergunta feita depois do `marco`? Por texto, a pergunta do agente saiu e o modelo leu uma mensagem dele de
  # depois do último bloco dela: um "obrigado" que chegou antes não conta, nem o sim ao primeiro bloco do resumo. Na ligação, uma
  # fala dele depois de uma fala da agente, as duas depois do marco: a fala de antes da pergunta, transcrita com atraso, é gravada
  # antes da fala da agente. O marco do texto não serve na ligação: a pergunta é feita de novo nela.
  def respondeu_depois_de?(marco)
    return marco.key?('falas') && respondeu_na_ligacao?(marco['falas'].to_i) if @delivery.na_ligacao?

    pergunta = pergunta_depois_de(marco)
    pergunta.present? && ultima_lida.to_i > pergunta
  end

  # O último bloco que o agente mandou depois do `marco`, por texto. O que o canal recusou não chegou ao cliente: se foi o último, a
  # pergunta pode estar nele, e os de antes não valem por ela.
  def pergunta_depois_de(marco)
    id, estado = perguntas.where('messages.id > ?', marco['mensagem'].to_i).reorder(id: :desc).pick(:id, :status)
    id unless estado == 'failed'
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

  def respondeu_na_ligacao?(posicao)
    depois = falas.to_a.drop(posicao)
    pergunta = depois.index { |fala| fala['lado'] == 'agente' }
    pergunta.present? && depois.drop(pergunta + 1).any? { |fala| fala['lado'] == 'cliente' }
  end

  # As falas da ligação são gravadas de outro lugar enquanto ela corre (`Waha::Ligacoes::Ia::Ligacao#fala`): lidas do banco a cada vez.
  def falas
    return unless @delivery.na_ligacao? && @delivery.ligacao

    meta = @delivery.ligacao.class.where(id: @delivery.ligacao.id).pick(:meta).to_h
    Array(meta[Waha::Ligacoes::Ia::Ligacao::FALAS])
  end

  # O que o agente respondeu, em texto ou só em áudio: sem a minuta, a apólice, os boletos e os cartões da ligação, que saem sozinhos.
  def perguntas
    atributos = Autonomia::Agents::Tools::PendenciaDeEnvio::OBJETO_SQL
    do_agente = @delivery.conversation.messages.where(message_type: :outgoing, private: false, sender_type: 'AgentBot')
                         .where("#{atributos} ->> 'autonomia_agent_id' IS NOT NULL")
                         .where("#{atributos} ->> ? IS NULL AND #{atributos} ->> ? IS NULL", *SAEM_SOZINHOS)
    ::Crm::Ai::Ligacoes.sem_cartoes(do_agente)
  end

  # Sem o cartão da ligação da API oficial, que não é fala do cliente.
  def recebidas
    mensagens = @delivery.conversation.messages.sem_importadas.chat.incoming
    ::Crm::Ai::Ligacoes.sem_cartoes(mensagens)
  end
end
