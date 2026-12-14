# O motor do WhatsApp sem resposta, visto pelas telas (#3388). Cada consulta prende uma das poucas linhas do servidor web até o limite.
# Por isso, depois da primeira sem resposta, só uma tela pergunta de novo a cada 10 segundos, e as outras recebem "não deu para ver" na
# hora. A primeira resposta, ou um pedido de reconexão aceito, volta tudo ao normal.
#
# Vale para o motor inteiro, e não por sessão: ele espera no máximo 3 segundos por uma sessão travada. Quem não responde dentro do
# limite é ele. Cada pergunta tem a sua marca: a lista de conectores lenta não esconde o estado das caixas. Erro que o motor respondeu,
# como sessão que não existe (404), não conta.
module Waha::Conexoes::SemResposta
  VEZ = 10.seconds
  # Sem ninguém perguntar por este tempo, a próxima tela pergunta sem esperar a vez.
  LEMBRA_POR = 2.minutes
  PERGUNTAS = %i[estado conectores sessoes].freeze

  # O estado da sessão, com o limite de tela. Levanta Waha::Client::Error, como o cliente.
  def self.estado(client, sessao)
    consultar(:estado) { client.get_session(sessao, **Waha::Client::LIMITE_DA_SESSAO).to_h }
  end

  def self.consultar(pergunta, &)
    marcada = Rails.cache.read(chave(pergunta))
    raise Waha::Client::Timeout, 'motor sem resposta há poucos segundos' if marcada && !pegar_a_vez(pergunta)

    perguntar(pergunta, marcada, &)
  end

  def self.esquecer(*perguntas)
    perguntas = PERGUNTAS if perguntas.empty?
    Rails.cache.delete_multi(perguntas.flat_map { |pergunta| [chave(pergunta), vez(pergunta)] })
  end

  def self.perguntar(pergunta, marcada)
    resposta = yield
    esquecer(pergunta) if marcada
    resposta
  rescue Waha::Client::Error, Waha::Conexoes::SessaoDaCaixa::NaoConfere => e
    if sem_resposta?(e)
      marcar(pergunta)
    elsif marcada
      esquecer(pergunta)
    end
    raise
  end

  # Recusa da conferência e resposta que não dá para ler também são resposta. Pública: a aba do WhatsApp API usa a mesma régua
  # (#3407).
  def self.sem_resposta?(erro)
    erro.is_a?(Waha::Client::Error) && !erro.is_a?(Waha::Client::InvalidResponse) && erro.status.nil?
  end

  def self.marcar(pergunta)
    Rails.cache.write(chave(pergunta), true, expires_in: LEMBRA_POR)
    Rails.cache.write(vez(pergunta), true, expires_in: VEZ)
  end

  def self.pegar_a_vez(pergunta)
    Rails.cache.write(vez(pergunta), true, expires_in: VEZ, unless_exist: true)
  end

  def self.chave(pergunta)
    "waha/sem_resposta/#{pergunta}"
  end

  def self.vez(pergunta)
    "#{chave(pergunta)}/vez"
  end
  private_class_method :perguntar, :marcar, :pegar_a_vez, :chave, :vez
end
