# ATÉ QUANDO A GARANTIA PRECISA VALER (#3984): o contrato mais o tempo que ele pede depois do fim. A conta é daqui, não do modelo, e vai
# escrita (`conta_do_prazo`) para o cliente conferir. Sem a data de partida, diz qual falta (`falta_para_a_data_final`): o agente pergunta
# só ela e chama a ferramenta de novo. A data que o cliente disse vale mais que a do documento.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Prazo
  PARTICIPAR = 'participar_da_licitacao'.freeze
  # As que acompanham o contrato mesmo quando o documento não diz até quando valem. O adiantamento e a manutenção têm prazo próprio.
  DO_CONTRATO = %w[assinar_o_contrato adicional_por_preco_baixo].freeze
  FORA = %w[recurso_trabalhista outra].freeze
  # Mais que isto é erro de leitura: ~27 anos em dias.
  MAIOR = 10_000
  EM_MESES = { 'meses' => 1, 'anos' => 12 }.freeze
  NOMES = { 'dias' => %w[dia dias], 'meses' => %w[mês meses], 'anos' => %w[ano anos] }.freeze
  FALTA_O_INICIO = 'a data de início do contrato (a da assinatura, ou a que o documento manda contar)'.freeze
  FALTA_O_FIM = 'até quando o contrato vale'.freeze
  FALTA_A_PROPOSTA = 'a data da entrega da proposta'.freeze
  FALTA_A_DATA = 'a data final da garantia: o documento conta o prazo de outro jeito, descrito em validade'.freeze

  def initialize(lido, inicio: nil, fim: nil)
    @lido = lido
    @do_cliente = { 'inicio' => dia(inicio), 'fim' => dia(fim) }
  end

  def dados
    @lido.merge('garantias' => @lido['garantias'].to_a.map { |garantia| garantia.merge(da_garantia(garantia)) })
  end

  private

  def da_garantia(garantia)
    prazo = garantia['prazo']
    return {} unless garantia['exigida'] && com_conta?(garantia['para'], prazo)

    partida, nome, falta = de_onde_conta(garantia['para'], prazo)
    ate = partida && (prazo ? somar(partida, prazo) : partida)
    ate ? { 'garantia_ate' => ate.iso8601, 'conta_do_prazo' => conta(nome, partida, prazo, ate) } : { 'falta_para_a_data_final' => falta }
  end

  def com_conta?(para, prazo)
    prazo ? FORA.exclude?(para) : DO_CONTRATO.include?(para)
  end

  # -> [a data de onde conta, o nome dela, o que perguntar sem ela]
  def de_onde_conta(para, prazo)
    case prazo ? prazo['conta_de'] : 'fim_do_contrato'
    when 'fim_do_contrato' then [fim, 'fim do contrato', falta_para_o_fim]
    when 'inicio_do_contrato' then [inicio, 'início do contrato', falta_o_inicio]
    when 'entrega_da_proposta' then [(dia(@lido['entrega_ate']) if para == PARTICIPAR), 'entrega da proposta', FALTA_A_PROPOSTA]
    else [nil, nil, FALTA_A_DATA]
    end
  end

  def inicio
    @inicio ||= @do_cliente['inicio'] || dia(@lido['inicio']) || assinatura
  end

  # O início que o cliente disse refaz o fim: o do documento partia de outra data.
  def fim
    @fim ||= @do_cliente['fim'] || (do_prazo if @do_cliente['inicio']) || dia(@lido['fim']) || do_prazo
  end

  def do_prazo
    somar(inicio, vigencia) if inicio && vigencia
  end

  # O prazo só da execução acaba antes do contrato: a garantia sairia curta.
  def vigencia
    prazo = @lido['prazo_do_contrato']
    prazo unless prazo.to_h['so_execucao']
  end

  # A data do contrato assinado, quando o prazo conta da assinatura.
  def assinatura
    dia(@lido['data_do_documento']) if @lido['tipo'] == 'contrato' && @lido['prazo_do_contrato'].to_h['conta_de'] == 'assinatura'
  end

  # Com a data de partida, a conta só não sai pelo prazo: dia útil, por exemplo.
  def falta_o_inicio
    inicio ? FALTA_A_DATA : FALTA_O_INICIO
  end

  def falta_para_o_fim
    return FALTA_A_DATA if fim

    vigencia && NOMES.key?(vigencia['unidade']) && inicio.nil? ? FALTA_O_INICIO : FALTA_O_FIM
  end

  # Mês e ano acabam no dia de mesmo número do começo (Código Civil, art. 132, § 3º). Dia útil depende do calendário da cidade: sem conta.
  def somar(data, prazo)
    quantidade = prazo['quantidade'].to_i
    return unless quantidade.between?(1, MAIOR)
    return data + quantidade if prazo['unidade'] == 'dias'

    meses = EM_MESES[prazo['unidade']]
    data >> (quantidade * meses) if meses && quantidade * meses <= MAIOR / 30
  end

  def conta(nome, partida, prazo, ate)
    return "#{nome} em #{escrito(partida)}, sem tempo a mais" if prazo.nil?

    quantidade = prazo['quantidade']
    "#{nome} em #{escrito(partida)} + #{quantidade} #{NOMES.fetch(prazo['unidade'])[quantidade == 1 ? 0 : 1]} = garantia até #{escrito(ate)}"
  end

  def escrito(data)
    data.strftime('%d/%m/%Y')
  end

  def dia(texto)
    Date.strptime(texto.to_s.strip.first(10), '%Y-%m-%d')
  rescue Date::Error
    nil
  end
end
