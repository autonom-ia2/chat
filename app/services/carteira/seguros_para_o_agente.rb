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
# As coberturas e o pagamento (Carteira::Coberturas) são longos: vão os do `seguro` pedido (a posição dele nesta lista) ou, sem
# pedido, os do único que vale hoje. Nos outros, `coberturas` diz como pedir. O que ainda não foi lido entra na fila agora: `lendo`
# diz o quê e de qual seguro, e quem chama volta com a resposta (Autonomia::Agents::Operate::CoberturaLidaJob). As parcelas de quem
# não perguntou delas esperam a pergunta: a leitura é paga.
#
# O que a lista e as parcelas não respondem é procurado no texto inteiro da apólice (`procurar`, #4184; Procura): aí vai só o seguro de que
# ele fala, com o que está escrito.
#
# O PDF pedido (#4146) é de um seguro só: o da posição, o da placa que ele mandou ou o único que vale. Sem dar para saber qual,
# ninguém escolhe por ele. Aqui se diz de qual é (`pdf`); quem manda é a ferramenta.
#
# Tudo junto cabe no teto da saída de uma ferramenta (`Tools::Bound::MAX_OUTPUT_CHARS`): cortada no meio, ela perderia os outros seguros.
class Carteira::SegurosParaOAgente
  COBERTURA = Carteira::Coberturas::COBERTURA
  PARCELA = Carteira::Coberturas::PARCELA
  PDF = Carteira::Coberturas::PDF
  TEXTO = Carteira::Coberturas::TEXTO
  MAXIMO = 8
  COBERTURAS_MAXIMO = 2_800
  # O que os seguros e as coberturas podem ocupar: o teto da saída sem a orientação, os nomes dos campos, a assistência de
  # outro carro (Carteira::AssistenciaPelaPlaca) e o aviso de outro seguro a conferir (Carteira::FichaDoNumero#atencao).
  ESPACO = 3_600
  # O mesmo, na consulta de um seguro só com o que se achou no texto dele.
  ESPACO_DO_TEXTO = 4_250
  # A página de cada trecho, de onde ele é e o que fazer com eles (Procura::COMO_RESPONDER) ou o aviso de que faltou um (Procura::FALTOU).
  EM_VOLTA_DOS_TRECHOS = 800
  # A descrição comprida do bem, em cada um dos seguros, tomaria o lugar das coberturas.
  BEM_MAXIMO = 70
  PARA_VER = 'consulte de novo com este `seguro`'.freeze
  SEM_COBERTURAS = 'não lidas: passe a pergunta para a equipe'.freeze
  PROCURE = 'não vieram na leitura: consulte de novo com a pergunta dele em `procurar`'.freeze
  A_LER = 'ainda não lidas: se ele perguntou disso, consulte de novo com `cobertura` true'.freeze
  LENDO = 'a caminho: você responde daqui a pouco, numa outra mensagem'.freeze
  SEM_PARCELAS = 'a apólice não diz aqui: passe a pergunta para a equipe'.freeze
  PARCELAS_A_LER = 'ainda não lido: se ele perguntou disso, consulte de novo com `parcela` true'.freeze
  PDF_DE_QUAL = 'ele tem mais de um seguro. Se ele já disse qual, ou pediu todas, consulte de novo com o número do `seguro`, uma vez para ' \
                'cada um; se não disse, pergunte de qual é a apólice'.freeze
  PDF_LENDO = 'a caminho: o PDF chega daqui a pouco, noutra mensagem sua. Diga que já manda'.freeze
  PDF_COM_A_EQUIPE = 'o PDF não sai por aqui: diga que a equipe já manda e passe para ela, com o pedido dele'.freeze
  HA_MAIS_COBERTURAS = 'esta lista não tem tudo: o que não está aqui, consulte de novo com a pergunta dele em `procurar`'.freeze
  E_A_DELE = 'é a que o cliente mandou; se ele não falou de outro bem, é deste seguro que ele fala'.freeze
  # Os outros da mesma placa: a frase inteira em cada um tomaria o lugar das coberturas.
  TAMBEM_E_A_DELE = 'a que ele mandou'.freeze
  A_CONFERIR = 'veja com `procurar`'.freeze
  OUTROS = 'ele tem outros seguros, que não estão nesta consulta'.freeze
  ANTIGO = 1.year
  VALE = 0
  VAI_VALER = 1
  VENCEU = 2
  CANCELADO = 3

  # O primeiro fim de vigência que ainda aparece.
  def self.desde(account) = Carteira::Selo.hoje(account) - ANTIGO

  # Depois do `call`, { assunto => seguro }. lendo: o que está sendo lido e o agente volta para dizer. lidas: o que já foi lido, com
  # ou sem resposta.
  attr_reader :lendo, :lidas

  # apolices: os seguros dele (relation). perguntou: o que ele quer saber (Carteira::Coberturas::ASSUNTOS). procurar: a pergunta que só o
  # texto responde. conversa: onde o agente consegue voltar a falar quando a leitura terminar.
  def initialize(account, apolices, seguro: nil, placa: nil, perguntou: [], procurar: nil, conversa: nil) # rubocop:disable Metrics/ParameterLists
    @account = account
    @apolices = apolices
    @seguro = seguro.to_i
    @placa = Carteira::ClienteDoNumero.placa(placa)
    @perguntou = perguntou
    @procurar = procurar.presence
    @conversa = conversa
    @hoje = Carteira::Selo.hoje(account)
    @lendo = {}
    @lidas = {}
  end

  # -> { seguros: [{ tipo:, seguradora:, ... }] }, com `ha_mais: true` quando passa de MAXIMO.
  def call
    atuais = sem_as_trocadas.sort_by { |apolice| ordem(apolice) }
    @mostrados = atuais.first(MAXIMO)
    @detalhado = detalhado
    return do_texto if @procurar && de_qual(TEXTO)

    { seguros: a_lista, ha_mais: (true if atuais.size > MAXIMO) }.compact
  end

  # Depois do `call`. -> o seguro cujo PDF pode sair agora, ou o que o agente diz a quem o pediu.
  def pdf = @pdf ||= que_pode_sair

  # Depois do `call`. -> o seguro de que ele perguntou, ou nil: não deu para saber qual é, ou ele já não responde disto.
  def de_qual(assunto)
    return do_pdf if assunto == PDF

    @detalhado if @detalhado && fase(@detalhado) < VENCEU
  end

  private

  def a_lista
    pagamento = pagamento_do_detalhado
    @espaco = (ESPACO - [*@mostrados.map { |apolice| dados(apolice) }, pagamento].sum { |parte| parte.to_json.length }).clamp(0, COBERTURAS_MAXIMO)
    um_a_um(pagamento).tap { pdf if @perguntou.include?(PDF) }
  end

  def um_a_um(pagamento)
    @mostrados.each.with_index(1).map do |apolice, posicao|
      { seguro: posicao, **dados(apolice), pagamento: (pagamento if apolice == @detalhado), coberturas: coberturas(apolice) }.compact
    end
  end

  # Só o seguro de que ele fala, para os trechos caberem.
  def do_texto
    Carteira::TextoDoPdf.na_hora(@detalhado, volta: @conversa.nil?) if Carteira::Coberturas.pode_procurar?(@detalhado)
    achado = case leitura(@detalhado, TEXTO)
             when :lida then Procura.do_seguro(@detalhado, @procurar, espaco_dos_trechos)
             when :lendo then { procura: LENDO }
             else { procura: Procura::NAO_DEU }
             end
    dele = { seguro: @mostrados.index(@detalhado) + 1, **dados(@detalhado), **achado }
    { seguros: [dele], outros: (OUTROS if @mostrados.many?) }.compact.tap { pdf if @perguntou.include?(PDF) }
  end

  # Aqui vai um seguro só: o espaço dos outros é dos trechos.
  def espaco_dos_trechos = [ESPACO_DO_TEXTO - EM_VOLTA_DOS_TRECHOS - dados(@detalhado).to_json.length, COBERTURAS_MAXIMO].max

  def que_pode_sair
    apolice = do_pdf
    return PDF_DE_QUAL if apolice.nil?
    return PDF_COM_A_EQUIPE unless apolice.pdf.attached?
    return apolice if Carteira::Coberturas.pdf_reconhecido?(apolice)

    leitura(apolice, PDF) == :lendo ? PDF_LENDO : PDF_COM_A_EQUIPE
  end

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

  def dados(apolice)
    bem = Carteira::BemSemPlaca.new(apolice)
    { tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora, numero_da_apolice: apolice.numero,
      o_que_esta_segurado: bem.texto&.truncate(BEM_MAXIMO), placa: a_placa(apolice),
      comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601,
      apolice_lida: (LidaDiferente.do_seguro(apolice, @hoje) if apolice == @detalhado),
      situacao: situacao(apolice), dias_para_terminar: (Carteira::Selo.dias(apolice, hoje: @hoje) if fase(apolice) == VALE),
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil }.compact
  end

  # O de que ele perguntou, quando tem a placa; senão, o primeiro que tem.
  def a_placa(apolice) = ((com_a_placa.first == apolice ? E_A_DELE : TAMBEM_E_A_DELE) if da_placa?(apolice))

  def com_a_placa = [@detalhado, *@mostrados].compact.select { |apolice| da_placa?(apolice) }

  # Só do que vale ou vai valer.
  def coberturas(apolice)
    return if fase(apolice) >= VENCEU
    return PARA_VER unless apolice == @detalhado

    case leitura(apolice, COBERTURA)
    when :lida
      lidas = Carteira::Coberturas.de(apolice)
      lidas['linhas'].present? ? Lista.que_cabe(lidas, @espaco) : sem_resposta(apolice, SEM_COBERTURAS)
    when :lendo then LENDO
    when :a_ler then A_LER
    else SEM_COBERTURAS
    end
  end

  # Como nas coberturas, só do que vale ou vai valer.
  def pagamento_do_detalhado
    return if @detalhado.nil? || fase(@detalhado) >= VENCEU

    case leitura(@detalhado, PARCELA)
    when :lida
      lidas = Carteira::Coberturas.parcelas_de(@detalhado)
      lidas.present? ? Pagamento.do_seguro(lidas, @hoje) : sem_resposta(@detalhado, SEM_PARCELAS)
    when :lendo then LENDO
    when :a_ler then PARCELAS_A_LER
    else SEM_PARCELAS
    end
  end

  # A leitura não trouxe, e o texto ainda pode dizer.
  def sem_resposta(apolice, com_a_equipe) = Carteira::Coberturas.pode_procurar?(apolice) ? PROCURE : com_a_equipe

  # -> :lida, :lendo (o agente volta com a resposta), :a_ler (dá para ler, se ele perguntar) ou nil (só a equipe).
  def leitura(apolice, assunto)
    if Carteira::Coberturas.pronta?(apolice, assunto)
      @lidas[assunto] = apolice
      return :lida
    end

    perguntou = @perguntou.include?(assunto)
    return se_perguntar(apolice) unless perguntou || assunto == COBERTURA

    Carteira::Coberturas.pedir(apolice, agora: true)
    return unless volta?(apolice, assunto)
    return :a_ler unless perguntou

    @lendo[assunto] = apolice
    :lendo
  end

  def se_perguntar(apolice)
    :a_ler if @conversa && Carteira::Coberturas.liberada?(@account) && apolice.pdf.attached?
  end

  # Um pedido de leitura tem uma volta só por assunto: a que já saiu não é prometida de novo.
  def volta?(apolice, assunto)
    @conversa.present? && Carteira::Coberturas.lendo?(apolice) &&
      !Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice, assunto).publicado?(@conversa)
  end

  # A posição que não existe não esconde as coberturas do único que vale.
  def detalhado = da_posicao || o_unico(@mostrados.select { |apolice| fase(apolice) == VALE })

  # O cliente também pede o PDF do que venceu, quando é o único que ele tem.
  def do_pdf
    da_posicao || o_unico(@mostrados.select { |apolice| da_placa?(apolice) }) || detalhado || o_unico(@mostrados)
  end

  def da_posicao = (@mostrados[@seguro - 1] if @seguro.between?(1, @mostrados.size))

  def o_unico(apolices) = (apolices.first if apolices.one?)

  def da_placa?(apolice) = @placa.present? && Carteira::BemSemPlaca.new(apolice).placas.include?(@placa)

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
