# O QUE A LIA PERGUNTA (#3504 PR 4): a corretora liga, além do mínimo da cotação, perguntas que o formulário do AGGER
# aceita. Só entra o que a cotação usa (decisão do Rodrigo, 09/12): o catálogo por ramo é nosso, curado do formulário
# de cada ramo (`Parametros.de_auto`, o schema guardado na conexão), e não tem texto livre. Auto primeiro.
#
# - As fixas são o mínimo do manual do especialista (`especialista_auto.md` §3): a tela as mostra com cadeado, e elas
#   não vão para a instrução, porque o especialista já pede.
# - As ligáveis guardam só os ids ligados, em `config[CHAVE]` (`{ 'auto' => [ids] }`), fora das escolhas da corretora
#   (`DadosDaCorretora` reescreve aquela chave inteira).
# - Quem pergunta é a Lia (o agente principal), e não o especialista (decisão do Rodrigo): as ligadas entram no fim da
#   instrução dela (`texto_da_instrucao`), e as respostas vão ao especialista no pedido, como todo dado da conversa.
#   O manual do especialista continua sem perguntar nada além do mínimo por iniciativa própria.
# - O texto que a corretora lê é da tela (i18n `AGENTS.COTACAO.PERGUNTAS`, pelo id). O `pergunte` é o que a Lia lê.
module Autonomia::Insurance::QuoteAgent::Perguntas
  CHAVE = 'perguntas_da_cotacao'.freeze
  B = ::Autonomia::Insurance::QuoteAgent::Builder

  class PerguntaInvalida < B::EscolhaInvalidaError; end

  CATALOGO = {
    'auto' => [
      { id: 'novo_ou_renovacao', bloco: 'basico', fixa: true },
      { id: 'placa', bloco: 'basico', fixa: true },
      { id: 'cep', bloco: 'basico', fixa: true },
      { id: 'cpf', bloco: 'basico', fixa: true },
      { id: 'uso', bloco: 'carro', pergunte: 'para que o carro é usado: particular, trabalho, aplicativo ou táxi' },
      { id: 'garagem_casa', bloco: 'carro',
        pergunte: 'se o carro dorme em garagem em casa e, se dorme, se o portão é eletrônico ou manual' },
      { id: 'garagem_trabalho', bloco: 'carro', pergunte: 'se o carro fica em garagem no trabalho' },
      { id: 'garagem_escola', bloco: 'carro', pergunte: 'se o carro fica em garagem na escola ou na faculdade' },
      { id: 'km_por_mes', bloco: 'carro', pergunte: 'quantos quilômetros o carro roda por mês, mais ou menos' },
      { id: 'rastreador', bloco: 'carro', pergunte: 'se o carro tem rastreador e, se tiver, de qual empresa' },
      { id: 'kit_gas', bloco: 'carro', pergunte: 'se o carro tem kit gás' },
      { id: 'blindado', bloco: 'carro', pergunte: 'se o carro é blindado' },
      { id: 'estado_civil', bloco: 'quem_dirige', pergunte: 'o estado civil de quem mais dirige o carro' },
      { id: 'habilitacao', bloco: 'quem_dirige', pergunte: 'desde quando quem mais dirige tem carteira de motorista' },
      { id: 'jovem_condutor', bloco: 'quem_dirige',
        pergunte: 'se alguém com menos de 26 anos dirige o carro e, se dirige, a idade dessa pessoa' },
      { id: 'pcd', bloco: 'quem_dirige', pergunte: 'se quem dirige é pessoa com deficiência' },
      { id: 'sinistros', bloco: 'seguro_anterior', pergunte: 'se acionou o seguro anterior no último ano, e quantas vezes' }
    ].freeze
  }.freeze
  RAMOS = CATALOGO.keys.freeze
  # Como o ramo aparece para a Lia: o mesmo nome da seção 5 do `principal.md`.
  NOME_DO_RAMO = { 'auto' => 'seguro de carro (auto)' }.freeze

  def self.ligaveis(ramo) = CATALOGO.fetch(ramo).reject { |item| item[:fixa] }

  # -> os ids ligados do ramo, na ordem do catálogo. Recusa o ramo que não tem catálogo e o id que não é ligável (a
  # fixa não se liga nem se desliga; o id desconhecido não entra calado).
  def self.conferir!(ramo, ids)
    raise PerguntaInvalida.new('ramo sem perguntas', campo: 'perguntas') unless RAMOS.include?(ramo)
    raise PerguntaInvalida.new('perguntas fora do formato', campo: 'perguntas') unless ids.is_a?(Array)

    validos = ligaveis(ramo).map { |item| item[:id] }
    raise PerguntaInvalida.new('pergunta fora do catálogo', campo: 'perguntas') unless (ids.map(&:to_s) - validos).empty?

    validos & ids.map(&:to_s)
  end

  # -> o agente, com os ids ligados de cada ramo que veio (`{ 'auto' => [ids] }`). O ramo que não veio fica como está.
  # Sob a trava do agente, como `DadosDaCorretora`: duas gavetas salvando juntas não apagam uma o que a outra gravou.
  def self.trocar!(agent, por_ramo)
    raise PerguntaInvalida.new('perguntas fora do formato', campo: 'perguntas') unless por_ramo.is_a?(Hash)

    novos = por_ramo.to_h { |ramo, ids| [ramo.to_s, conferir!(ramo.to_s, ids)] }
    agent.with_lock do
      config = agent.config.to_h
      agent.update!(config: config.merge(CHAVE => ligadas_guardadas(config).merge(novos)))
    end
    agent
  end

  def self.ligadas_guardadas(config)
    guardadas = config[CHAVE]
    guardadas.is_a?(Hash) ? guardadas : {}
  end

  # -> os ids ligados do ramo, só os que o catálogo ainda tem (um id que saiu do catálogo some sem quebrar o turno).
  def self.ligadas(agent, ramo)
    ids = ligadas_guardadas(agent.config.to_h)[ramo]
    return [] unless ids.is_a?(Array)

    ligaveis(ramo).map { |item| item[:id] } & ids.map(&:to_s)
  end

  # -> o que a tela mostra: `{ 'auto' => [{ id, bloco, fixa, tirada }] }`, na ordem do catálogo.
  def self.para_a_tela(agent)
    RAMOS.index_with do |ramo|
      ligadas_do_ramo = ligadas(agent, ramo)
      CATALOGO.fetch(ramo).map do |item|
        { 'id' => item[:id], 'bloco' => item[:bloco], 'fixa' => item[:fixa] == true,
          'tirada' => !item[:fixa] && ligadas_do_ramo.exclude?(item[:id]) }
      end
    end
  end

  # -> a seção que vai no fim da instrução da Lia, ou nil quando a corretora não ligou nada (o texto fica o de sempre).
  def self.texto_da_instrucao(agent)
    ramos = RAMOS.filter_map do |ramo|
      ids = ligadas(agent, ramo)
      next if ids.empty?

      itens = ligaveis(ramo).select { |item| ids.include?(item[:id]) }
      lista = itens.each_with_index.map { |item, indice| "#{indice + 1}. #{item[:pergunte].upcase_first}." }
      "Quando for cotar #{NOME_DO_RAMO.fetch(ramo)}:\n#{lista.join("\n")}"
    end
    return nil if ramos.empty?

    [CABECALHO, *ramos, RODAPE].join("\n\n")
  end

  CABECALHO = <<~TEXTO.strip.freeze
    ## 15. O que a corretora pede para você perguntar

    Além do que o especialista pedir, a corretora quer que você pergunte à pessoa o que está abaixo. Pergunte junto
    com o que faltar, numa mensagem só e com as suas palavras, antes de pedir a cotação. O que a pessoa já disse você
    não pergunta de novo (seção 4.2), e o que ela não souber ou não quiser responder fica de fora: a cotação sai sem.
    As respostas vão ao especialista no pedido, como todo dado da conversa.
  TEXTO
  # O especialista de auto cota moto sem perguntar nada a mais (`especialista_auto.md` §3): a lista é de carro, e no
  # veículo em que uma pergunta não faz sentido ela fica de fora.
  RODAPE = <<~TEXTO.strip.freeze
    Pule a pergunta que não faz sentido para o veículo: em moto, só pergunte o que vale para moto. Fora dessas e do que o
    especialista pedir, nada mais se pergunta por iniciativa sua.
  TEXTO
end
