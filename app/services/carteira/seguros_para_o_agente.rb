# Os seguros de quem já se sabe quem é (Carteira::ClienteDoNumero#seguros), na forma que o agente lê para responder ao cliente (#4030).
# Só o que a corretora tem guardado. Sai o que o cliente pode ouvir sobre o próprio seguro; não saem o CPF, o nascimento,
# a placa, o CEP, a renovação por dentro (card, etapa, quem cuida) nem o nome da ficha, que pode ser outra pessoa.
#
# A placa também sai da descrição do bem (Carteira::BemSemPlaca). Quem tem mais de um carro pergunta por ela: o seguro da
# placa que ele mandou vem com `placa`, que diz isso sem escrevê-la. Quando nenhuma bate, nada é dito: a placa errada de
# antes faria o agente duvidar do seguro certo.
#
# O que vale hoje vem primeiro. Na renovação antecipada as duas apólices aparecem: a de agora, que vale até o fim dela, e a
# nova, que ainda não começou. A de antes só sai depois de terminar. O cancelado e o vencido aparecem com a situação
# deles, só do último ano: o cliente pergunta por eles, e o agente não pode dizer que não existem.
#
# As coberturas (Carteira::Coberturas) são longas: vão as do `seguro` pedido (a posição dele nesta lista) ou, sem pedido,
# as do único que vale hoje. Nos outros, `coberturas` diz como pedir. A que ainda não foi lida entra na fila agora: `lendo` diz
# de qual seguro, e quem chama volta com a resposta (Autonomia::Agents::Operate::CoberturaLidaJob). Tudo junto cabe
# no teto da saída de uma ferramenta (`Tools::Bound::MAX_OUTPUT_CHARS`): cortada no meio, ela perderia os outros seguros.
class Carteira::SegurosParaOAgente
  MAXIMO = 8
  COBERTURAS_MAXIMO = 2_800
  # O que os seguros e as coberturas podem ocupar: o teto da saída sem a orientação, os nomes dos campos, a assistência de
  # outro carro (Carteira::AssistenciaPelaPlaca) e o aviso de outro seguro a conferir (Carteira::FichaDoNumero#atencao).
  ESPACO = 4_650
  PARA_VER = 'consulte de novo com este `seguro`'.freeze
  SEM_COBERTURAS = 'não lidas: passe a pergunta para a equipe'.freeze
  A_LER = 'ainda não lidas: se ele perguntou disso, consulte de novo com `cobertura` true'.freeze
  LENDO = 'a caminho: você responde daqui a pouco, numa outra mensagem'.freeze
  HA_MAIS_COBERTURAS = 'esta lista pode estar incompleta: o que não está aqui, diga que não conseguiu confirmar e passe para a equipe'.freeze
  E_A_DELE = 'é a que o cliente mandou; se ele não falou de outro bem, é deste seguro que ele fala'.freeze
  A_CONFERIR = 'a conferir com a equipe'.freeze
  ANTIGO = 1.year
  VALE = 0
  VAI_VALER = 1
  VENCEU = 2
  CANCELADO = 3

  # O primeiro fim de vigência que ainda aparece.
  def self.desde(account) = Carteira::Selo.hoje(account) - ANTIGO

  # Depois do `call`, e nil quando não há. lendo: o seguro cuja apólice está sendo lida. lida: aquele cuja leitura já terminou, com ou sem coberturas.
  attr_reader :lendo, :lida

  # apolices: os seguros dele (relation). cobertura: ele perguntou de cobertura. conversa: onde o agente consegue voltar a falar
  # quando a leitura terminar.
  def initialize(account, apolices, seguro: nil, placa: nil, cobertura: false, conversa: nil) # rubocop:disable Metrics/ParameterLists
    @account = account
    @apolices = apolices
    @seguro = seguro.to_i
    @placa = Carteira::ClienteDoNumero.placa(placa)
    @cobertura = cobertura
    @conversa = conversa
    @hoje = Carteira::Selo.hoje(account)
  end

  # -> { seguros: [{ tipo:, seguradora:, ... }] }, com `ha_mais: true` quando passa de MAXIMO.
  def call
    atuais = sem_as_trocadas.sort_by { |apolice| ordem(apolice) }
    mostrados = atuais.first(MAXIMO)
    @detalhado = detalhado(mostrados)
    @espaco = (ESPACO - mostrados.sum { |apolice| dados(apolice).to_json.length }).clamp(0, COBERTURAS_MAXIMO)
    { seguros: mostrados.each.with_index(1).map { |apolice, posicao| { seguro: posicao, **linha(apolice) } },
      ha_mais: (true if atuais.size > MAXIMO) }.compact
  end

  private

  def sem_as_trocadas
    apolices = @apolices.where(fim_vigencia: self.class.desde(@account)..).to_a
    trocadas = apolices.filter_map(&:apolice_anterior_id)
    apolices.reject { |apolice| fase(apolice) == VENCEU && trocadas.include?(apolice.id) }
  end

  def fase(apolice)
    return CANCELADO if apolice.cancelado_em
    return VENCEU if apolice.fim_vigencia < @hoje

    apolice.inicio_vigencia && apolice.inicio_vigencia > @hoje ? VAI_VALER : VALE
  end

  # O que vale, quem termina antes; o que já passou, o mais recente antes.
  def ordem(apolice)
    fase = fase(apolice)
    fim = apolice.fim_vigencia.jd
    [fase, fase >= VENCEU ? -fim : fim, apolice.id]
  end

  def linha(apolice)
    { **dados(apolice), coberturas: coberturas(apolice) }.compact
  end

  def dados(apolice)
    bem = Carteira::BemSemPlaca.new(apolice)
    { tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora, numero_da_apolice: apolice.numero,
      o_que_esta_segurado: bem.texto, placa: (E_A_DELE if bem.placas.include?(@placa)),
      comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601,
      situacao: situacao(apolice), dias_para_terminar: (Carteira::Selo.dias(apolice, hoje: @hoje) if fase(apolice) == VALE),
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil }.compact
  end

  # Só do que vale ou vai valer.
  def coberturas(apolice)
    return if fase(apolice) >= VENCEU
    return PARA_VER unless apolice == @detalhado

    lidas = Carteira::Coberturas.de(apolice)
    return pedir_a_leitura(apolice) if lidas.nil?

    @lida = apolice
    lidas['linhas'].any? ? que_cabem(lidas) : SEM_COBERTURAS
  end

  def pedir_a_leitura(apolice)
    Carteira::Coberturas.pedir(apolice, agora: true)
    return SEM_COBERTURAS unless volta?(apolice)
    return A_LER unless @cobertura

    @lendo = apolice
    LENDO
  end

  # Um pedido de leitura tem uma volta só: a que já saiu não é prometida de novo.
  def volta?(apolice)
    @conversa.present? && Carteira::Coberturas.lendo?(apolice) &&
      !Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).publicado?(@conversa)
  end

  # A posição que não existe não esconde as coberturas do único que vale.
  def detalhado(mostrados)
    return mostrados[@seguro - 1] if @seguro.between?(1, mostrados.size)

    valendo = mostrados.select { |apolice| fase(apolice) == VALE }
    valendo.first if valendo.one?
  end

  def em_texto(linha)
    valores = linha.slice(*Carteira::Coberturas::Perguntar::VALORES).map { |nome, valor| "#{nome}: #{valor}" }
    a_conferir = Array(linha['conferir']).map { |nome| "#{nome}: #{A_CONFERIR}" }
    [linha['nome'], ('NÃO contratada' unless linha['contratada']), *valores, *a_conferir].compact.join(' | ')
  end

  # Quando não cabem todas, as que têm telefone vêm primeiro: é o que o cliente precisa na emergência, e na apólice elas
  # costumam ser as últimas.
  def em_ordem(linhas)
    return linhas if linhas.sum { |linha| em_texto(linha).length } <= @espaco

    linhas.partition { |linha| linha['telefone'] }.flatten(1)
  end

  def que_cabem(lidas)
    linhas = em_ordem(lidas['linhas']).map { |linha| em_texto(linha) }
    tamanho = 0
    cabem = linhas.take_while { |linha| (tamanho += linha.length) <= @espaco }
    lidas['incompleta'] || cabem.size < linhas.size ? cabem + [HA_MAIS_COBERTURAS] : cabem
  end

  def situacao(apolice)
    case fase(apolice)
    when CANCELADO then 'cancelado'
    when VENCEU then apolice.renovado_em ? 'terminou e já foi renovado; a apólice nova está com a equipe' : 'venceu'
    when VAI_VALER then 'ainda não começou a valer'
    else valendo(apolice)
    end
  end

  def valendo(apolice)
    return 'valendo hoje, e já renovado' if apolice.renovado_em

    Carteira::Selo.com_renovacao_aberta?(apolice) ? 'valendo hoje, com a renovação em andamento' : 'valendo hoje'
  end
end
