# O "SIM" DO CLIENTE À EMISSÃO (#3967): a emissão não se desfaz, então não basta o modelo dizer que ele confirmou. Na conversa por
# texto, a última mensagem que o modelo leu precisa ser de depois da minuta, e nenhuma pode ter chegado desde então: pode ser
# "espere". Na ligação vale o que o modelo ouviu, e a ligação fica no registro; o que ele escrever no WhatsApp depois que a ferramenta
# começou também segura a emissão.
class Autonomia::Agents::Tools::Native::SeguroGarantia::SimDoCliente
  # O canal aceita o PDF segundos depois de a mensagem nascer, e o "sim" escrito nesse meio-tempo é de quem ainda não o viu.
  CHEGADA = 10.seconds
  SAEM_SOZINHOS = [Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta::CHAVE,
                   Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDosDocumentos::CHAVE].freeze

  # A mensagem que o canal recusou depois da pergunta dos supostos fica no marco da pergunta (#3989): o reenvio pelo painel apaga a
  # recusa da mensagem, e a confirmação dada antes dele não vale pelo que só chegou depois. A mensagem e o que sai para o canal não
  # mudam. Chamado pela RecusaNaGarantiaListener.
  def self.recusa_do_canal(mensagem)
    return unless mensagem.outgoing? && !mensagem.private?

    cotacoes = Autonomia::Agents::CotacaoDeGarantia.where(conversation_id: mensagem.conversation_id)
    cotacoes.where("cotacao -> 'supostos_perguntados' IS NOT NULL").find_each do |cotacao|
      cotacao.with_lock do
        marco = cotacao.cotacao['supostos_perguntados'].to_h
        next if mensagem.id <= marco['mensagem'].to_i || marco['recusada']

        cotacao.update!(cotacao: cotacao.cotacao.merge('supostos_perguntados' => marco.merge('recusada' => true)))
      end
    end
  end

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

  # -> onde a conversa está agora (#3984): a mensagem mais nova dela e, na ligação, quantas falas já foram gravadas e a hora (`em`,
  # segundos desde 1970, como o `comecou` das falas da agente). A pergunta que o agente vai fazer vem depois disto.
  def marco
    gravadas = falas
    { 'mensagem' => @delivery.conversation.messages.maximum(:id).to_i, 'falas' => gravadas&.size,
      'em' => (Time.current.to_f.round(3) if gravadas) }.compact
  end

  # O cliente respondeu à pergunta feita depois do `marco`? Por texto, a pergunta do agente saiu e o modelo leu uma mensagem dele de
  # depois do último bloco dela: um "obrigado" que chegou antes não conta, nem o sim ao primeiro bloco do resumo. Na ligação, uma
  # fala dele depois da pergunta da agente (`pergunta_na_ligacao`): a fala de antes da pergunta, transcrita com atraso, é gravada
  # antes dela. O marco do texto não serve na ligação: a pergunta é feita de novo nela.
  def respondeu_depois_de?(marco)
    return marco.key?('falas') && respondeu_na_ligacao?(marco) if @delivery.na_ligacao?

    pergunta = pergunta_depois_de(marco)
    pergunta.present? && ultima_lida.to_i > pergunta
  end

  # O último bloco que o agente mandou depois do `marco`, por texto. O que o canal recusou não chegou ao cliente, e pode ser o que dizia
  # o dado suposto (#3989): com qualquer bloco recusado depois do marco, a pergunta não vale e é feita de novo. O marco anda com ela
  # (`SupostosNaEmissao#ja_perguntado?`), e a recusa de antes não volta a contar.
  def pergunta_depois_de(marco)
    depois = perguntas.where('messages.id > ?', marco['mensagem'].to_i)
    depois.reorder(id: :desc).pick(:id) unless recusada_depois_de?(marco)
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

  # Qualquer mensagem da conversa que o canal recusou depois do marco: a que está recusada agora, ou a que já foi e a equipe reenviou
  # pelo painel (`recusada`, gravada no marco por `SimDoCliente.recusa_do_canal`): a reenviada pode ter chegado só depois do "sim".
  def recusada_depois_de?(marco)
    return true if marco['recusada']

    @delivery.conversation.messages.where(message_type: :outgoing, private: false, status: :failed)
             .exists?(['messages.id > ?', marco['mensagem'].to_i])
  end

  # A resposta é a fala do cliente que terminou depois da pergunta, pelo relógio da sessão (`fim_ms`, no Live): a transcrição chega fora
  # de ordem, e o "sim" dito antes da pergunta pode ser gravado depois dela, e a resposta, antes. Sem esse relógio, vale a ordem.
  def respondeu_na_ligacao?(marco)
    meta = meta_da_ligacao
    return false if marco['em'].blank? || meta[Waha::Ligacoes::Ia::Ligacao::AUDIO_CAIDO]

    depois = Array(meta[Waha::Ligacoes::Ia::Ligacao::FALAS]).drop(marco['falas'].to_i)
    desde = [marco['em'].to_f, meta[Waha::Ligacoes::Ia::Ligacao::AUDIO_PERDIDO_ATE].to_f].max
    indice = depois.index { |fala| pergunta_na_ligacao?(fala, desde) }
    indice.present? && depois.each_with_index.any? { |fala, outro| resposta?(fala, outro, depois[indice], indice) }
  end

  def resposta?(fala, indice, pergunta, da_pergunta)
    return false unless fala['lado'] == 'cliente'
    return fala['fim_ms'].to_f > pergunta['fim_ms'].to_f if fala['fim_ms'] && pergunta['fim_ms']

    indice > da_pergunta
  end

  # A fala é gravada quando acaba de ser transcrita, e a que já estava saindo na hora da recusa ("vou emitir, um instante") seria
  # gravada depois do marco (#3988). A pergunta é a fala da agente que começou depois dele e depois da última vez que o áudio se perdeu
  # (`desde`), fora da espera do sistema (a frase dita enquanto a ferramenta ou o backend ainda trabalha não é a pergunta) e que o
  # cliente não cortou falando por cima: o "pode emitir" dito por cima seria gravado depois dela. A fala sem `comecou` não conta.
  def pergunta_na_ligacao?(fala, desde)
    fala['lado'] == 'agente' && !fala['espera'] && !fala['cortada'] && fala['comecou'].to_f > desde
  end

  # As falas da ligação são gravadas de outro lugar enquanto ela corre (`Waha::Ligacoes::Ia::Ligacao#fala`): lidas do banco a cada vez.
  def falas
    return unless @delivery.na_ligacao? && @delivery.ligacao

    Array(meta_da_ligacao[Waha::Ligacoes::Ia::Ligacao::FALAS])
  end

  def meta_da_ligacao
    return {} unless @delivery.ligacao

    @delivery.ligacao.class.where(id: @delivery.ligacao.id).pick(:meta).to_h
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
