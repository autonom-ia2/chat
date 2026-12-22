# Os seguros de um CPF já confirmado (Carteira::ClienteDoNumero), na forma que o agente lê para responder ao cliente (#4030).
# Só o que a corretora tem guardado. Sai o que o cliente pode ouvir sobre o próprio seguro; não saem o CPF, o nascimento,
# a placa, o CEP, a renovação por dentro (card, etapa, quem cuida) nem o nome da ficha, que pode ser outra pessoa.
#
# A placa costuma vir dentro da descrição do bem, copiada da apólice, e sai dela (`bem_sem_placa`). Quem errou a placa e
# se confirmou pelo nascimento ficava sem resposta: o modelo comparava as duas e concluía que era outro carro.
#
# O que vale hoje vem primeiro. Na renovação antecipada as duas apólices aparecem: a de agora, que vale até o fim dela, e a
# nova, que ainda não começou. A de antes só sai depois de terminar. O cancelado e o vencido aparecem com a situação
# deles, só do último ano: o cliente pergunta por eles, e o agente não pode dizer que não existem.
#
# As coberturas (Carteira::Coberturas) são longas: vão as do `seguro` pedido (a posição dele nesta lista) ou, sem pedido,
# as do único que vale hoje. Nos outros, `coberturas` diz como pedir. A que ainda não foi lida entra na fila agora. Tudo junto cabe
# no teto da saída de uma ferramenta (`Tools::Bound::MAX_OUTPUT_CHARS`): cortada no meio, ela perderia os outros seguros.
class Carteira::SegurosParaOAgente
  MAXIMO = 8
  COBERTURAS_MAXIMO = 2_800
  PARA_VER = 'consulte de novo com este `seguro`'.freeze
  SEM_COBERTURAS = 'não lidas: passe a pergunta para a equipe'.freeze
  HA_MAIS_COBERTURAS = 'esta lista pode estar incompleta: o que não está aqui, diga que não conseguiu confirmar e passe para a equipe'.freeze
  A_CONFERIR = 'a conferir com a equipe'.freeze
  ANTIGO = 1.year
  ROTULO_DA_PLACA = 'PLACA'.freeze
  PALAVRAS_DA_PLACA = (1..3)
  VALE = 0
  VAI_VALER = 1
  VENCEU = 2
  CANCELADO = 3

  def initialize(account, documento, seguro: nil)
    @account = account
    @documento = documento
    @seguro = seguro.to_i
    @hoje = Carteira::Selo.hoje(account)
  end

  # -> { seguros: [{ tipo:, seguradora:, ... }] }, com `ha_mais: true` quando passa de MAXIMO.
  def call
    atuais = sem_as_trocadas.sort_by { |apolice| ordem(apolice) }
    mostrados = atuais.first(MAXIMO)
    @detalhado = detalhado(mostrados)
    { seguros: mostrados.each.with_index(1).map { |apolice, posicao| { seguro: posicao, **linha(apolice) } },
      ha_mais: (true if atuais.size > MAXIMO) }.compact
  end

  private

  def sem_as_trocadas
    apolices = Carteira::Apolice.where(account_id: @account.id, dono_documento: @documento, fim_vigencia: (@hoje - ANTIGO)..).to_a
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
    { tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora, numero_da_apolice: apolice.numero,
      o_que_esta_segurado: bem_sem_placa(apolice), comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601,
      situacao: situacao(apolice), dias_para_terminar: (Carteira::Selo.dias(apolice, hoje: @hoje) if fase(apolice) == VALE),
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil,
      coberturas: coberturas(apolice) }.compact
  end

  def bem_sem_placa(apolice)
    palavras = apolice.bem.to_s.split
    fica = []
    until palavras.empty?
      quantas = PALAVRAS_DA_PLACA.find { |n| placa_em?(palavras.first(n), apolice.placa) }
      quantas ? palavras.shift(quantas) : fica << palavras.shift
    end
    fica.pop while fica.any? && so_letras_e_digitos(fica.last).empty?
    fica.join(' ').presence
  end

  # "TST4E30", "TST-4E30", "TST 4E30" ou "Placa: TST4E30". Sem a placa guardada, só a que vem com o rótulo: solta, ela pode
  # ser o nome do modelo.
  def placa_em?(palavras, placa)
    junto = so_letras_e_digitos(palavras.join)
    valor = junto.delete_prefix(ROTULO_DA_PLACA)
    valor == placa || (valor != junto && Carteira::DadosDoSegurado.placa?(valor))
  end

  def so_letras_e_digitos(texto)
    texto.upcase.delete(Carteira::ClienteDoNumero::FORA_DA_PLACA)
  end

  # Só do que vale ou vai valer.
  def coberturas(apolice)
    return if fase(apolice) >= VENCEU
    return PARA_VER unless apolice == @detalhado

    lidas = Carteira::Coberturas.de(apolice)
    Carteira::Coberturas.pedir(apolice, agora: true) if lidas.nil?
    lidas && lidas['linhas'].any? ? que_cabem(lidas) : SEM_COBERTURAS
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
    return linhas if linhas.sum { |linha| em_texto(linha).length } <= COBERTURAS_MAXIMO

    linhas.partition { |linha| linha['telefone'] }.flatten(1)
  end

  def que_cabem(lidas)
    linhas = em_ordem(lidas['linhas']).map { |linha| em_texto(linha) }
    tamanho = 0
    cabem = linhas.take_while { |linha| (tamanho += linha.length) <= COBERTURAS_MAXIMO }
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
