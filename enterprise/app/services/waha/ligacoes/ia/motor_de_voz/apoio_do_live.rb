# O backend das ferramentas do GPT-Live (#3659), visto pelo motor de voz Live. O modelo de voz não chama ferramenta:
# delega a um modelo de texto (Voz::SessaoLive::APOIO), e o que ele faz chega embrulhado (`response.event`), com os nomes
# do Responses. Aqui isso vira os eventos da Ponte:
# - as ferramentas pedidas saem juntas, quando a resposta do backend termina (seguir com uma saída faltando é
#   recusado): a agente segue falando ("um momento", os lembretes da espera) enquanto a Ponte as executa. Devolvida a
#   última saída (`devolveu`), o backend segue: a rodada se conclui sempre, também quando a ferramenta é a de encerrar;
# - a resposta sem ferramenta é a final, que o modelo de voz fala: só o uso sai;
# - o uso do backend é por token, com o nome do modelo dele.
class Waha::Ligacoes::Ia::MotorDeVoz::ApoioDoLive
  MODELO = Autonomia::Agents::Voz::SessaoLive::APOIO

  # A configuração da delegação recusada: o Live valida depois do início, a sessão segue aberta e o backend não responde
  # (guia da OpenAI, live-delegation). #3759.
  RECUSADA = 'responses_validation_failed'.freeze

  # Um erro do modelo (do Live ou do backend) como eventos: vai ao log com a mensagem; se for falta de crédito, termina a
  # ligação; se for a delegação recusada, a Ponte deixa de esperar o backend (EsperaDoApoio).
  def self.erro(erro)
    dados = erro.to_h
    codigos = [dados['code'], dados['type']].compact.map(&:to_s)
    eventos = [[:errou, dados['code'], dados['message']]]
    eventos << [:sem_credito] if codigos.intersect?(Crm::Ai::ResponsesClient::Error::SEM_CREDITO)
    eventos << [:apoio_falhou, :recusada] if codigos.include?(RECUSADA)
    eventos
  end

  def initialize
    @chamadas = []
    @a_devolver = 0
  end

  # Da delegação até a resposta final: a vez é da agente, mesmo calada.
  def ocupado?
    @ocupado
  end

  def delegou
    @ocupado = true
  end

  # Uma saída voltou ao backend. Verdadeiro quando era a última da rodada: é a hora de mandar o backend seguir.
  def devolveu
    @a_devolver -= 1
    @a_devolver.zero?
  end

  # `evento`: o de dentro de um `response.event`. `delegacao`: o id da delegação que ele responde (#3848), que vai com a
  # resposta final: a Ponte sabe qual pedido da agente terminou e se outro ainda está na fila.
  def chegou(evento, delegacao = nil)
    case evento['type']
    when 'response.output_item.done' then pediu_ferramenta(evento['item'].to_h)
    when 'response.completed' then respondeu(evento['response'].to_h, delegacao)
    when 'response.failed' then falhou(evento['response'].to_h)
    else []
    end
  end

  private

  def pediu_ferramenta(item)
    @chamadas << { nome: item['name'], argumentos: item['arguments'], id: item['call_id'] } if item['type'] == 'function_call'
    []
  end

  def respondeu(resposta, delegacao)
    custo = [:custo, MODELO, resposta['usage']]
    @ocupado = @chamadas.any?
    return [custo, [:apoio_voltou, delegacao]] if @chamadas.empty?

    chamadas = @chamadas
    @chamadas = []
    @a_devolver = chamadas.size
    [custo, [:respondeu, { despedida: false, chamadas: chamadas }]]
  end

  def falhou(resposta)
    @ocupado = false
    @chamadas = []
    eventos = [[:custo, MODELO, resposta['usage']]] + self.class.erro(resposta['error'])
    eventos.any? { |evento| evento.first == :apoio_falhou } ? eventos : eventos + [[:apoio_falhou]]
  end
end
