# O que uma automação nova (`Autonomia::Automacao::Definicao`) faria, lido da receita, sem rodar nada. A mesma automação se
# escreve de muitos jeitos: a condição no "Só se" do gatilho ou num "se", a espera por tempo ou até algo acontecer. Por isso
# aqui se anda por ela com uma situação ("a caixa está aberta", "ninguém atendeu") e se olha o que rodaria.
#
# `agora`: os valores que se sabe no começo. `depois`: os que passam a valer quando a automação espera. Do que não está em
# nenhum dos dois não se sabe a resposta: a condição pode dar certo ou não. Cada jeito de a automação terminar é uma execução
# à parte: a mensagem num caminho do "decidir" e o webhook no outro nunca saem juntos.
module BateriaDoGuia::Receitas
  # Um passo que rodaria: `minutos` desde o gatilho; `esperou`: já tinha passado por alguma espera.
  Feito = Struct.new(:passo, :minutos, :esperou, keyword_init: true)
  # Uma execução possível, até onde se andou.
  Execucao = Struct.new(:minutos, :esperou, :parou, :feitos, keyword_init: true)

  ETIQUETAS = 'PATCH conversations/:conversation_id/labels/alterar'.freeze
  ATRIBUIR = 'POST conversations/:conversation_id/assignments'.freeze
  MOVER_CARD = 'POST crm/cards/:id/move'.freeze
  ALTERAR_CARD = ['PATCH crm/cards/:id', 'PUT crm/cards/:id'].freeze

  # Só leem. Todo o resto muda algo ou fala com alguém.
  SEM_EFEITO = %w[extrair consultar].freeze
  # Os passos de dentro rodam numa execução filha: o "parar" dali não para a mãe.
  COM_FILHA = %w[em_outro_registro repetir_lista].freeze
  MINUTOS = { 'minutos' => 1, 'horas' => 60, 'dias' => 1440, 'meses' => 43_200 }.freeze

  module_function

  # Os passos de cada execução possível.
  def execucoes(receita, agora = {}, depois: {})
    return [] if Array(receita.dig('gatilho', 'filtros')).any? { |filtro| passa(filtro, agora) == false }

    comeco = Execucao.new(minutos: 0, esperou: false, parou: false, feitos: [])
    Caminhada.new(agora, depois).andar(receita['passos'], [comeco]).map(&:feitos)
  end

  # Tudo o que roda em alguma delas.
  def que_rodam(receita, agora = {}, depois: {})
    execucoes(receita, agora, depois: depois).flatten.uniq
  end

  # C27: a automação de "fora do horário" faria alguma coisa com a caixa aberta? Esperar a caixa fechar não serve de
  # condição: a conversa que chegou às 10h receberia o aviso às 18h.
  def age_com_a_caixa_aberta?(receita)
    que_rodam(receita, { 'conversa.no_horario' => true }).any?
  end

  # C27: o que elas fazem, juntas, com a caixa fechada e o cliente abrindo uma conversa que ainda não é de ninguém. De cada uma,
  # a execução mais completa: a etiqueta num ramo e a mensagem no outro nunca saem na mesma conversa.
  def com_a_caixa_fechada(receitas)
    agora = { 'conversa.no_horario' => false, 'conversa.status' => 'open', 'conversa.responsavel_id' => nil,
              'mensagem.tipo' => 'recebida', 'mensagem.primeira' => true }
    receitas.flat_map { |receita| execucoes(receita, agora).max_by(&:size).to_a }
  end

  # O que os passos pedem, já como texto, para comparar com o que a pessoa pediu.
  def tipos(feitos) = feitos.map { |feito| feito.passo['tipo'] }
  def do_tipo(feitos, tipo) = feitos.map(&:passo).select { |passo| passo['tipo'] == tipo }
  def times_avisados(feitos) = avisados(feitos, 'times')
  def pessoas_avisadas(feitos) = avisados(feitos, 'pessoas')
  def avisados(feitos, quem) = do_tipo(feitos, 'avisar').flat_map { |passo| Array(passo.dig('para', quem)) }.map(&:to_s)
  def etiquetas(feitos) = do_corpo(feitos, [ETIQUETAS], 'por')
  def times(feitos) = do_corpo(feitos, [ATRIBUIR], 'team_id')
  def etapas(feitos) = do_corpo(feitos, [MOVER_CARD], 'stage_id')
  def donos_do_card(feitos) = do_corpo(feitos, ALTERAR_CARD, 'owner_id')

  # O corpo pode vir aberto ou dentro do envelope da rota (`{card: {owner_id: 1}}`): os dois são aceitos.
  def do_corpo(feitos, acoes, campo)
    corpos = feitos.map(&:passo).select { |passo| acoes.include?(passo['acao']) }.map { |passo| passo['corpo'].to_h }
    corpos.flat_map { |corpo| [corpo, *corpo.values.grep(Hash)] }.flat_map { |corpo| Array(corpo[campo]) }.map(&:to_s)
  end

  # "Em 1 dia" é daqui a 24 horas ou amanhã: para quem vai ligar para o cliente, é o mesmo dia.
  def retorno_em_um_dia?(retorno)
    retorno.dig('quando', 'dia') == 'amanha' || (retorno['daqui'].present? && minutos(retorno['daqui']) == 1440)
  end

  def minutos(duracao)
    duracao['valor'] * MINUTOS.fetch(duracao['unidade'])
  end

  # Todos os passos, os de dentro também.
  def todos(passos)
    Array(passos).flat_map { |passo| [passo, *Autonomia::Automacao::Receita.ramos(passo).flat_map { |ramo| todos(ramo) }] }
  end

  # true, false ou nil, quando não dá para saber.
  def passa(condicao, valores)
    return grupo(condicao['todas'], valores, decide: false) if condicao['todas']
    return grupo(condicao['alguma'], valores, decide: true) if condicao['alguma']

    campo = condicao.dig('campo', '$valor')
    compara(condicao['op'], valores[campo], condicao['valor'].to_s) if valores.key?(campo)
  end

  def grupo(condicoes, valores, decide:)
    respostas = condicoes.map { |condicao| passa(condicao, valores) }
    return decide if respostas.include?(decide)

    respostas.include?(nil) ? nil : !decide
  end

  def compara(operador, atual, valor)
    case operador
    when 'igual', 'diferente' then (atual.to_s == valor) == (operador == 'igual')
    when 'contem', 'nao_contem' then Array(atual).map(&:to_s).include?(valor) == (operador == 'contem')
    when 'vazio', 'preenchido' then (atual.nil? || atual == [] || atual == '') == (operador == 'vazio')
    end
  end

  # Anda pelos passos levando todas as execuções possíveis.
  class Caminhada
    Receitas = BateriaDoGuia::Receitas

    def initialize(agora, depois)
      @agora = agora
      @depois = agora.merge(depois)
    end

    def andar(passos, execucoes)
      Array(passos).reduce(execucoes) do |ate_aqui, passo|
        ate_aqui.flat_map { |execucao| execucao.parou ? [execucao] : um(passo, execucao) }.uniq
      end
    end

    private

    # Um tipo por linha: a complexidade é a lista.
    def um(passo, execucao) # rubocop:disable Metrics/CyclomaticComplexity
      case passo['tipo']
      when 'parar' then [com(execucao, parou: true)]
      when 'se' then escolher(passo, execucao)
      when 'esperar' then [com(execucao, minutos: execucao.minutos + Receitas.minutos(passo['duracao']), esperou: true)]
      when 'esperar_ate' then esperar_ate(passo, execucao)
      when 'decidir' then decidir(passo, execucao)
      when *Receitas::COM_FILHA then ramos(passo, execucao).map { |fim| com(fim, parou: false) }
      else fazer(passo, execucao)
      end
    end

    # O ramo de dentro (o "se recusar" do webhook, a resposta de quem aprova) pode rodar ou não.
    def fazer(passo, execucao)
      unless Receitas::SEM_EFEITO.include?(passo['tipo'])
        feito = Feito.new(passo: passo, minutos: execucao.minutos, esperou: execucao.esperou)
        execucao = com(execucao, feitos: [*execucao.feitos, feito])
      end
      [execucao, *ramos(passo, execucao)]
    end

    def ramos(passo, execucao)
      Autonomia::Automacao::Receita.ramos(passo).flat_map { |ramo| andar(ramo, [execucao]) }
    end

    def escolher(passo, execucao)
      resposta = Receitas.passa(passo['condicao'], valores(execucao))
      galhos = { true => %w[entao], false => %w[senao], nil => %w[entao senao] }.fetch(resposta)
      galhos.flat_map { |galho| andar(passo[galho], [execucao]) }
    end

    # A IA escolhe um caminho, ou nenhum. Os do "de novo" não seguem em frente.
    def decidir(passo, execucao)
      de_novo = Array(passo.dig('de_novo', 'caminhos'))
      caminhos = [*passo['caminhos'], { 'chave' => 'nenhum', 'passos' => passo['nenhum'] }]
      caminhos.flat_map do |caminho|
        fins = andar(caminho['passos'], [execucao])
        de_novo.include?(caminho['chave']) ? fins.map { |fim| com(fim, parou: true) } : fins
      end
    end

    # A condição que já vale, ou que passa a valer na espera, deixa seguir na hora. Senão o prazo vence: roda o "se vencer" e
    # continua. Nesse meio-tempo o cliente pode escrever ou não. Sem prazo, conta como se ela valesse mais tarde.
    def esperar_ate(passo, execucao)
      esperando = com(execucao, esperou: true)
      return [esperando] if Receitas.passa(passo['condicao'], @depois)

      prazo = passo['prazo'].is_a?(Hash) ? Receitas.minutos(passo['prazo']) : 0
      [esperando, *andar(passo['a_cada_mensagem'], [esperando])].uniq.flat_map do |fim|
        fim.parou ? [fim] : andar(passo['se_vencer'], [com(fim, minutos: execucao.minutos + prazo)])
      end
    end

    def valores(execucao) = execucao.esperou ? @depois : @agora

    def com(execucao, **mudou) = Execucao.new(**execucao.to_h, **mudou)
  end
end
