# O QUE AVISAR SOBRE AS DATAS E OS PRAZOS DO DOCUMENTO (#3984): o que não foi achado no texto e o que as partes dizem de jeitos
# diferentes. A data final da garantia sai deles (`Edital::Prazo`), e uma data errada deixa a apólice curta. Fora da `Conferencia` só pelo
# tamanho.
module Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::AvisosDoPrazo
  PRAZO_DO_CONTRATO = 'o prazo do contrato'.freeze
  PRAZO_DA_GARANTIA = 'até quando a garantia precisa valer'.freeze
  PRAZO_A_CONFIRMAR = 'O prazo do contrato não foi achado palavra por palavra no texto: confirme com o cliente até quando o contrato vale.'.freeze
  DATA_A_CONFIRMAR = 'Não achei no texto %<data>s: confirme com o cliente antes de usar.'.freeze
  # A data do documento fora da conta da data final: a resposta vai direto para a cotação, e a leitura não volta a ser chamada por ela.
  DATA_DA_COTACAO = 'Não achei no texto a data do documento (%<data>s): confirme com o cliente e mande a certa em data_do_documento ' \
                    'na cotação. A data final da garantia não depende dela: não chame a leitura de novo por isso; chamando por outro motivo, mande ' \
                    'a mesma em data_do_documento.'.freeze
  SO_EXECUCAO = 'O documento traz só o prazo de execução, e a garantia acompanha a vigência do contrato, que costuma ser maior: pergunte a ' \
                'vigência ao cliente.'.freeze
  # O que faz dois prazos do contrato serem o mesmo: doze meses da assinatura e doze da ordem de serviço acabam em dias diferentes.
  MESMO_PRAZO = %w[quantidade unidade conta_de].freeze
  Prazo = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Prazo
  # As datas que entram na conta da data final da garantia (`Edital::Prazo`).
  DATAS = { 'inicio' => 'o início do contrato', 'fim' => 'o fim do contrato', 'data_do_documento' => 'a data do documento',
            'entrega_ate' => 'a entrega da proposta' }.freeze

  private

  # -> [{ 'campo', 'aviso' }]: o `Edital::Prazo` tira os que o cliente já respondeu, porque a leitura guardada não muda.
  def a_confirmar(lido)
    do_prazo(lido).map { |aviso| { 'campo' => 'prazo_do_contrato', 'aviso' => aviso } } + das_datas(lido)
  end

  def do_prazo(lido)
    prazo = lido['prazo_do_contrato']
    return [] if prazo.nil? || antes_do_contrato?(lido) || lido['garantias'].none? { |item| item['exigida'] }

    [(PRAZO_A_CONFIRMAR unless prazo['conferido']), (SO_EXECUCAO if prazo['so_execucao'])].compact
  end

  # A do portal das licitações não precisa estar no texto. A data do documento só entra na conta quando o contrato conta da
  # assinatura; fora dela, o cliente confirma direto para a cotação, e responder pela leitura não tiraria o aviso.
  def das_datas(lido)
    soltas = DATAS.except(*@oficial.keys).select { |campo, _nome| lido[campo] && !@texto.data?(lido[campo]) }
    soltas.map do |campo, nome|
      next { 'campo' => campo, 'aviso' => format(DATA_A_CONFIRMAR, data: "#{nome} (#{lido[campo]})") } unless fora_da_conta?(campo, lido)

      { 'campo' => 'data_da_cotacao', 'aviso' => format(DATA_DA_COTACAO, data: lido[campo]) }
    end
  end

  def fora_da_conta?(campo, lido)
    campo == 'data_do_documento' && !Prazo.da_assinatura?(lido)
  end

  # Os prazos de contrato que as partes trouxeram: a vigência, e o só de execução quando nenhuma a trouxe.
  def do_contrato
    prazos = @partes.pluck('prazo_do_contrato').compact
    prazos.reject { |prazo| prazo['so_execucao'] }.presence || prazos
  end

  # Partes que discordam: a conta usa o que acaba mais tarde, contado do mesmo dia pela regra do `Edital::Prazo`, e o aviso de que
  # discordam continua indo ao cliente, com todos (`prazos_do_contrato`). O `Edital::Prazo` compara de novo com o início de agora.
  # Partidas diferentes (a assinatura e a ordem de serviço) e o que não se soma (dia útil, que depende do calendário da cidade, ou um
  # prazo fora do razoável) não se comparam: o cliente diz até quando o contrato vale (`sem_comparar`).
  def mais_longo(prazos, data_do_documento)
    diferentes = prazos.uniq { |prazo| prazo.values_at(*MESMO_PRAZO) }
    return diferentes.first unless diferentes.many?

    partida = partida_da_comparacao(data_do_documento)
    return diferentes.first.merge('sem_comparar' => true) unless comparaveis?(diferentes, partida)

    diferentes.max_by { |prazo| Prazo.somar(partida, prazo) }
  end

  def comparaveis?(prazos, partida)
    prazos.pluck('conta_de').uniq.one? && prazos.all? { |prazo| Prazo.somar(partida, prazo) }
  end

  def partida_da_comparacao(data)
    Date.iso8601(data.to_s.first(10))
  rescue Date::Error
    Date.current
  end

  def prazos_que_valem
    lista = do_contrato.uniq { |prazo| prazo.values_at(*MESMO_PRAZO) }.map { |prazo| prazo_lido(prazo.slice(*MESMO_PRAZO, 'trecho')) }
    lista if lista.many?
  end

  def prazos_que_discordam
    [(PRAZO_DO_CONTRATO if tamanhos(do_contrato).many?),
     (PRAZO_DA_GARANTIA if prazos_das_garantias.each_value.any? { |prazos| prazos.uniq.many? })].compact
  end

  # -> { 'assinar_o_contrato' => [[o prazo, a data final], …] }, só das exigidas que dizem até quando valem.
  def prazos_das_garantias
    com_prazo = todos('garantias').select { |item| item['exigida'] && item['para'] != 'outra' }
    com_prazo.reject { |item| sem_prazo?(item) }.group_by { |item| item['para'] }
             .transform_values { |itens| itens.map { |item| [item['prazo'].to_h.slice('quantidade', 'unidade'), item['valida_ate']] } }
  end

  def tamanhos(prazos)
    prazos.map { |prazo| prazo&.slice(*MESMO_PRAZO) }.uniq
  end
end
