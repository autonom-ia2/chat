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
# - O especialista também recebe a lista (decisão do Rodrigo, 09/12, (b)): o manual dele manda cotar direto com os
#   quatro dados do mínimo, e sem a lista a cotação sairia antes de a Lia perguntar. O anexo (`texto_do_especialista`)
#   entra no fim do manual montado (`Builder.instrucao_mantida`), e ele devolve o que falta perguntar antes de cotar.
#   Só ele sabe o veículo (pela placa): é ele quem pula a pergunta que não vale para moto ou caminhão.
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
      # O AGGER recusa o condutor jovem sem a idade e o sexo: os dois vão na mesma pergunta.
      { id: 'jovem_condutor', bloco: 'quem_dirige',
        pergunte: 'se alguém com menos de 26 anos dirige o carro e, se dirige, a idade e o sexo dessa pessoa' },
      # PCD é do segurado no formulário (`insured.isPcd`), não de quem dirige: grupo próprio na tela.
      { id: 'pcd', bloco: 'quem_faz_o_seguro', pergunte: 'se quem faz o seguro é pessoa com deficiência' },
      # Só existe seguro anterior na renovação.
      { id: 'sinistros', bloco: 'seguro_anterior',
        pergunte: 'se for renovação, se acionou o seguro anterior no último ano, e quantas vezes (em seguro novo, não pergunte)' }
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

  # -> `{ ramo => ids }` conferidos, sem gravar: quem grava as perguntas junto com outra coisa confere antes, para a
  # recusa não deixar a outra gravada pela metade.
  def self.conferir_todas!(por_ramo)
    raise PerguntaInvalida.new('perguntas fora do formato', campo: 'perguntas') unless por_ramo.is_a?(Hash)

    por_ramo.to_h { |ramo, ids| [ramo.to_s, conferir!(ramo.to_s, ids)] }
  end

  # -> o agente, com os ids ligados de cada ramo que veio (`{ 'auto' => [ids] }`). O ramo que não veio fica como está.
  # Sob a trava do agente, como `DadosDaCorretora`: duas gavetas salvando juntas não apagam uma o que a outra gravou.
  def self.trocar!(agent, por_ramo)
    novos = conferir_todas!(por_ramo)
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
      lista = lista_numerada(agent, ramo)
      lista && "Quando for cotar #{NOME_DO_RAMO.fetch(ramo)}:\n#{lista}"
    end
    return nil if ramos.empty?

    [CABECALHO, *ramos, RODAPE].join("\n\n")
  end

  # -> o anexo que vai no fim do manual do especialista do ramo, ou nil sem pergunta ligada (o manual fica o de sempre).
  # #3574: só na Lia com as escolhas guardadas, a mesma condição da seção 15 (`Builder.instrucao_do_principal`). A Lia de
  # antes do #380 lê a instrução da coluna, sem a seção: com o anexo, o especialista travaria a cotação esperando
  # perguntas que ninguém faria.
  def self.texto_do_especialista(agent, ramo)
    return nil unless RAMOS.include?(ramo) && agent.config.to_h.key?(B::ESCOLHAS_DA_CORRETORA)

    lista = lista_numerada(agent, ramo)
    lista && [ANEXO_DO_ESPECIALISTA, lista].join("\n\n")
  end

  def self.lista_numerada(agent, ramo)
    ids = ligadas(agent, ramo)
    return nil if ids.empty?

    itens = ligaveis(ramo).select { |item| ids.include?(item[:id]) }
    itens.each_with_index.map { |item, indice| "#{indice + 1}. #{item[:pergunte].upcase_first}." }.join("\n")
  end

  CABECALHO = <<~TEXTO.strip.freeze
    ## 15. O que a corretora pede para você perguntar

    Além do que o especialista pedir, a corretora quer que você pergunte à pessoa o que está abaixo. Nem toda pergunta
    vale para moto ou caminhão, e quem consulta a placa e sabe o veículo é o especialista. Por isso, com o mínimo em
    mãos, mande ao especialista primeiro: ele diz quais destas ainda faltam e valem para o veículo. Pergunte quando ele
    pedir, ou antes, se a pessoa já disse qual é o veículo. Sem a placa, peça só o mínimo e deixe estas para depois.
    Pergunte com as suas palavras. O dado que falta vai junto, numa mensagem só; a pergunta que oferece opções (como o
    uso do carro ou o tipo de portão) segue a seção 4: uma escolha por mensagem. O que a pessoa já disse você não
    pergunta de novo (seção 4.2), e o que ela não souber ou não quiser responder fica de fora: a cotação sai sem.
    As respostas vão ao especialista no pedido, como todo dado da conversa.
  TEXTO
  # A Lia não sabe o veículo antes da placa: o especialista (no anexo dele) diz o que não vale para o veículo. Quando a
  # pessoa já disse que é moto ou caminhão, ela não espera por ele.
  RODAPE = <<~TEXTO.strip.freeze
    Se a pessoa disse que o seguro é de moto ou de caminhão, ou se o especialista disser que uma delas não vale para o
    veículo, não pergunte essa. Fora dessas e do que o especialista pedir, nada mais se pergunta por iniciativa sua.
  TEXTO
  # Sem crase nem travessão, como os manuais: o modelo copia o que lê (§B.1 do comum).
  ANEXO_DO_ESPECIALISTA = <<~TEXTO.strip.freeze
    ## O que a corretora desta conta pede para saber antes de cotar

    A corretora pediu que a cotação saia também com as respostas abaixo. É ela quem pede, não você: isto soma ao mínimo
    da §3 e vale acima do "nada além dos quatro" e do "cote direto" da §3, do que vem antes do primeiro preço na §4.4 e
    do item 14 da §6.
    Mesmo que os quatro do mínimo já tenham vindo, antes de chamar cotar_seguro procure cada uma no pedido e na
    conversa. Se alguma ainda não foi perguntada, não cote neste turno: ponha todas as que faltam
    no que falta perguntar (§B), numa vez só. Contam como respondidas, e você cota sem elas: a que a pessoa disse que
    não sabe ou não quer responder, e a que já foi perguntada e ficou sem resposta.
    O veículo decide o que vale. Com a placa em mãos, consulte-a antes de dizer o que falta, e pule a que não vale para
    o veículo (em moto, só o que vale para moto; em caminhão, só o que vale para caminhão).
    Sem a placa ainda, peça o mínimo e deixe as da corretora para quando souber o veículo.
    A de renovação só vale quando a apólice anterior é do segurado desta cotação e não traz o dado; aí ela vale acima
    do "sem perguntar" da §4.2. Em seguro novo, pule.
  TEXTO
end
