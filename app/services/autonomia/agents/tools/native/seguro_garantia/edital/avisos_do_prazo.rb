# O QUE AVISAR SOBRE AS DATAS E OS PRAZOS DO DOCUMENTO (#3984): o que não foi achado no texto e o que as partes dizem de jeitos
# diferentes. A data final da garantia sai deles (`Edital::Prazo`), e uma data errada deixa a apólice curta. Fora da `Conferencia` só pelo
# tamanho.
module Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::AvisosDoPrazo
  PRAZO_DO_CONTRATO = 'o prazo do contrato'.freeze
  PRAZO_DA_GARANTIA = 'até quando a garantia precisa valer'.freeze
  PRAZO_A_CONFIRMAR = 'O prazo do contrato não foi achado palavra por palavra no texto: confirme com o cliente até quando o contrato vale.'.freeze
  DATA_A_CONFIRMAR = 'Não achei no texto %<data>s: confirme com o cliente antes de usar.'.freeze
  SO_EXECUCAO = 'O documento traz só o prazo de execução, e a garantia acompanha a vigência do contrato, que costuma ser maior: pergunte a ' \
                'vigência ao cliente.'.freeze
  # Só para comparar prazos de unidades diferentes; a conta da data é do `Edital::Prazo`.
  DIAS_POR = { 'dias' => 1, 'dias_uteis' => 1.4, 'meses' => 30, 'anos' => 365 }.freeze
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

  # A do portal das licitações não precisa estar no texto.
  def das_datas(lido)
    soltas = DATAS.except(*@oficial.keys).select { |campo, _nome| lido[campo] && !@texto.data?(lido[campo]) }
    soltas.map { |campo, nome| { 'campo' => campo, 'aviso' => format(DATA_A_CONFIRMAR, data: "#{nome} (#{lido[campo]})") } }
  end

  # Os prazos de contrato que as partes trouxeram: a vigência, e o só de execução quando nenhuma a trouxe.
  def do_contrato
    prazos = @partes.pluck('prazo_do_contrato').compact
    prazos.reject { |prazo| prazo['so_execucao'] }.presence || prazos
  end

  # Partes que discordam: a conta usa o mais longo, que cobre os dois, e o aviso de que discordam continua indo ao cliente.
  def mais_longo(prazos)
    prazos.max_by { |prazo| prazo['quantidade'].to_i * DIAS_POR.fetch(prazo['unidade'], 0) }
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
    prazos.map { |prazo| prazo&.slice('quantidade', 'unidade') }.uniq
  end
end
