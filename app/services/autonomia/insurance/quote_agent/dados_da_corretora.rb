# A CORRETORA TROCA AS ESCOLHAS DA LIA DEPOIS DE CRIADA (#3518): o nome do agente, o nome e a apresentação da
# corretora, o jeito de atender e o horário da equipe, pela Cotação → Agente e pela página da Lia. As mesmas
# conferências da criação (`Escolhas.conferir_dados!`). O que não veio (nil) fica como está guardado; o nome que não
# veio é o da coluna, que é o que vale (`Agent#nome_da_lia`). A instrução do turno seguinte já sai com os dados novos
# (`Builder.instrucao_do_principal` lê as escolhas a cada montagem). Os especialistas e as ferramentas não mudam.
# #3574: só o texto que veio é conferido; o guardado já passou pela conferência quando entrou.
class Autonomia::Insurance::QuoteAgent::DadosDaCorretora
  Builder = ::Autonomia::Insurance::QuoteAgent::Builder
  Escolhas = ::Autonomia::Insurance::QuoteAgent::Escolhas
  # O dado da troca -> o campo das escolhas, para os textos que não vieram (`Escolhas.conferir_dados!(ja_aceitos:)`).
  TEXTOS = { nome_agente: 'nome_agente', nome_corretora: 'nome_corretora', sobre_corretora: 'sobre_corretora' }.freeze

  def initialize(agent:, nome_agente: nil, nome_corretora: nil, sobre_corretora: nil, horario_equipe: nil, # rubocop:disable Metrics/ParameterLists
                 comportamento: nil)
    @agent = agent
    @dados = { nome_agente: nome_agente, nome_corretora: nome_corretora, sobre_corretora: sobre_corretora,
               horario_equipe: horario_equipe, comportamento: comportamento }
  end

  # -> o agente, com o nome e as escolhas novas. Sob a trava do agente: duas gavetas salvando juntas não apagam uma o
  # que a outra gravou (cada uma manda só o assunto dela).
  def call
    nome_antes = @agent.name
    @agent.with_lock do
      guardado = Escolhas.da_lia(@agent) || {}
      valores = Escolhas.conferir_dados!(account: @agent.account, **com_o_guardado(guardado), ja_aceitos: ja_aceitos)
      novo = { config: @agent.config.to_h.merge(Builder::ESCOLHAS_DA_CORRETORA => valores) }
      novo[:name] = valores['nome_agente'] unless @dados[:nome_agente].nil?
      @agent.update!(novo)
    end
    # #3622: a voz acompanha o nome da Lia (fora da trava: é uma chamada ao modelo).
    ::Autonomia::Agents::VozDoNome.depois_da_troca!(@agent, nome_antes)
    @agent
  end

  private

  def ja_aceitos
    TEXTOS.filter_map { |dado, campo| campo if @dados[dado].nil? }
  end

  def com_o_guardado(guardado)
    {
      nome_agente: @dados[:nome_agente].nil? ? @agent.name : @dados[:nome_agente],
      nome_corretora: @dados[:nome_corretora].nil? ? guardado['nome_corretora'] : @dados[:nome_corretora],
      sobre_corretora: @dados[:sobre_corretora].nil? ? guardado['sobre_corretora'] : @dados[:sobre_corretora],
      horario: guardado['horario'],
      horario_equipe: @dados[:horario_equipe].nil? ? guardado[::Autonomia::Agents::HorarioDaEquipe::CHAVE] : @dados[:horario_equipe],
      comportamento: @dados[:comportamento].nil? ? guardado['comportamento'] : @dados[:comportamento]
    }
  end
end
