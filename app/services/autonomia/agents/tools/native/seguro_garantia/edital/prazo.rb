# ATÉ QUANDO A GARANTIA PRECISA VALER (#3984): o contrato mais o tempo que ele pede depois do fim. A conta é daqui, não do modelo, e vai
# escrita (`conta_do_prazo`) para o cliente conferir. Sem a data de partida, diz qual falta (`falta_para_a_data_final`): o agente pergunta
# só ela e chama a ferramenta de novo. A data que o cliente disse vale mais que a do documento.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Prazo
  PARTICIPAR = 'participar_da_licitacao'.freeze
  ENTREGA = 'entrega_da_proposta'.freeze
  # As que acompanham o contrato mesmo quando o documento não diz até quando valem. O adiantamento e a manutenção têm prazo próprio.
  DO_CONTRATO = %w[assinar_o_contrato adicional_por_preco_baixo].freeze
  FORA = %w[recurso_trabalhista processo_judicial outra].freeze
  # Mais que isto é erro de leitura: ~27 anos em dias.
  MAIOR = 10_000
  EM_MESES = { 'meses' => 1, 'anos' => 12 }.freeze
  NOMES = { 'dias' => %w[dia dias], 'meses' => %w[mês meses], 'anos' => %w[ano anos] }.freeze
  FALTA_O_INICIO = 'a data de início do contrato (a da assinatura, ou a que o documento manda contar)'.freeze
  FALTA_O_FIM = 'até quando o contrato vale'.freeze
  FALTA_A_PROPOSTA = 'a data da entrega da proposta'.freeze
  # A resposta a esta vai direto para o `fim` da cotação, sem conta.
  FALTA_A_DATA = 'a data final da garantia: o documento conta o prazo de outro jeito, descrito em validade'.freeze
  # Ela não pode acabar antes do contrato sem o cliente saber: com órgão público, a garantia vale pelo menos até o fim dele.
  ANTES_DO_FIM = 'a data final da garantia: pelo que o documento conta, ela acabaria em %<ate>s, antes do fim do contrato, em %<fim>s'.freeze
  # O fim lido antes do início: somar o tempo a mais esconderia o erro, e a garantia sairia curta.
  FIM_ANTES_DO_INICIO = 'até quando o contrato vale: o fim que achei (%<fim>s) vem antes do início (%<inicio>s)'.freeze
  # O contrato já em andamento (#3991): dito logo, antes de pedir o resto, porque a cotação dele vai para a equipe. Vai com o caso
  # montado (#3998), para a equipe não recomeçar do zero.
  JA_COMECOU = 'O contrato começou em %<inicio>s, há mais de dois meses. A garantia de contrato já em andamento passa pela equipe, que ' \
               'confere com a seguradora. Se essa data é só a do papel e o contrato ainda não começou, pergunte o dia em que ele ' \
               'começa e chame a leitura de novo com inicio_do_contrato. Se já começou, diga isso ao cliente logo, em uma frase, sem ' \
               'prometer que sai, e chame montar_caso_garantia com caso contrato_em_andamento e inicio %<inicio_iso>s, que leva o caso ' \
               'à equipe e diz se falta algo.'.freeze
  # O aditivo e a apólice de outra seguradora falam de um contrato que já existe: o início lido neles é o do contrato antigo, não o da
  # garantia de agora. Para eles, quem decide é a cotação, pelo início que ela usar.
  SEM_O_AVISO = [*Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Formato::ANTES_DO_CONTRATO,
                 *Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Formato::DE_PROCESSO, 'aditivo', 'apolice'].freeze
  DIAS_DE_CONTRATO_COMECADO = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia::DIAS_DE_CONTRATO_COMECADO
  # O aviso da leitura -> a data do cliente que o responde. O fim tem regra própria (`respondido?`).
  RESPONDEM = { 'prazo_do_contrato' => 'fim', 'inicio' => 'inicio', 'data_do_documento' => 'inicio', 'entrega_ate' => 'entrega',
                'data_da_cotacao' => 'documento' }.freeze

  def initialize(lido, inicio: nil, fim: nil, entrega: nil, documento: nil)
    @lido = lido
    @do_cliente = { 'inicio' => dia(inicio), 'fim' => dia(fim), 'entrega' => dia(entrega), 'documento' => dia(documento) }
  end

  def dados
    garantias = @lido['garantias'].to_a.map { |garantia| garantia.merge(cobre_o_contrato(garantia, da_garantia(garantia))) }
    { 'observacao' => observacao }.compact.merge(@lido.except('a_confirmar', 'observacao'), 'garantias' => garantias)
  end

  # A data do documento é o começo do contrato: o assinado, com o prazo contado da assinatura.
  def self.da_assinatura?(lido)
    lido['tipo'] == 'contrato' && lido['prazo_do_contrato'].to_h['conta_de'] == 'assinatura'
  end

  # Mês e ano acabam no dia de mesmo número do começo ou, sem ele no mês, no seguinte (Código Civil, art. 132, § 3º).
  # Dia útil depende do calendário da cidade: sem conta. A leitura compara os prazos que discordam por aqui (`AvisosDoPrazo`).
  def self.somar(data, prazo)
    quantidade = prazo['quantidade'].to_i
    return unless quantidade.between?(1, MAIOR)
    return data + quantidade if prazo['unidade'] == 'dias'

    meses = EM_MESES[prazo['unidade']]
    return unless meses && quantidade * meses <= MAIOR / 30

    final = data >> (quantidade * meses)
    final.day == data.day ? final : final + 1
  end

  private

  # A leitura fica guardada: o que o cliente já respondeu sai dos avisos aqui, a cada chamada.
  def observacao
    abertos = @lido['a_confirmar'].to_a.reject { |aberto| respondido?(aberto['campo']) }
    [ja_comecou, *abertos.pluck('aviso'), @lido['observacao']].compact.join(' ').presence
  end

  # Só quando a garantia que o documento pede é a do contrato (não a da licitação nem a do recurso).
  def ja_comecou
    return if SEM_O_AVISO.include?(@lido['tipo']) || inicio.nil? || inicio >= Date.current - DIAS_DE_CONTRATO_COMECADO
    return unless @lido['garantias'].to_a.any? { |garantia| garantia['exigida'] && [PARTICIPAR, *FORA].exclude?(garantia['para']) }

    format(JA_COMECOU, inicio: escrito(inicio), inicio_iso: inicio.iso8601)
  end

  # O fim do documento só sai da conta quando o cliente diz o fim, ou diz o início e a vigência refaz o fim a partir dele.
  def respondido?(campo)
    return @do_cliente['fim'].present? || (@do_cliente['inicio'].present? && do_prazo.present?) if campo == 'fim'

    RESPONDEM.key?(campo) && @do_cliente[RESPONDEM[campo]].present?
  end

  # Com prazos do contrato que não se comparam, só o fim que o cliente disser mostra se a garantia cobre o contrato.
  def cobre_o_contrato(garantia, conta)
    return ate_o_fim(garantia, conta) unless conta.present? && fim.nil? && sem_comparar? && DO_CONTRATO.include?(garantia['para'])

    { 'falta_para_a_data_final' => FALTA_O_FIM }
  end

  def ate_o_fim(garantia, conta)
    ate = dia(conta['garantia_ate'])
    return conta unless ate && fim && !fim_invertido? && DO_CONTRATO.include?(garantia['para'])
    return { 'falta_para_a_data_final' => format(ANTES_DO_FIM, ate: escrito(ate), fim: escrito(fim)) } if ate < fim

    fim_sem_conferir? ? conta.merge('conferido' => false) : conta
  end

  # O fim saiu de um prazo que não foi achado no texto.
  def fim_sem_conferir?
    vigencia.to_h['conferido'] == false && @do_cliente['fim'].nil? && fim == do_prazo
  end

  def da_garantia(garantia)
    return {} if !garantia['exigida'] || FORA.include?(garantia['para'])

    escrita = dia(garantia['valida_ate'])
    return { 'garantia_ate' => escrita.iso8601, 'conta_do_prazo' => "data escrita no documento: #{escrito(escrita)}" } if escrita

    garantia['prazo'] || DO_CONTRATO.include?(garantia['para']) ? da_conta(garantia) : {}
  end

  def da_conta(garantia)
    prazo = garantia['prazo']
    return { 'falta_para_a_data_final' => FALTA_A_DATA } if prazo.nil? && garantia['validade'].present? && !garantia['acompanha_o_contrato']

    partida, nome, falta = de_onde_conta(garantia['para'], prazo)
    ate = partida && (prazo ? somar(partida, prazo) : partida)
    ate ? { 'garantia_ate' => ate.iso8601, 'conta_do_prazo' => conta(nome, partida, prazo, ate) } : { 'falta_para_a_data_final' => falta }
  end

  # -> [a data de onde conta, o nome dela, o que perguntar sem ela]
  def de_onde_conta(para, prazo)
    case prazo ? prazo['conta_de'] : 'fim_do_contrato'
    when 'fim_do_contrato' then fim_invertido? ? [nil, nil, fim_antes_do_inicio] : [fim, 'fim do contrato', falta_para_o_fim]
    when 'inicio_do_contrato' then [inicio, 'início do contrato', falta_o_inicio]
    when ENTREGA then [entrega(para), 'entrega da proposta', FALTA_A_PROPOSTA]
    else [nil, nil, FALTA_A_DATA]
    end
  end

  def entrega(para)
    @do_cliente['entrega'] || dia(@lido['entrega_ate']) if para == PARTICIPAR
  end

  # Com prazos que contam de partidas diferentes (a assinatura e a ordem de serviço), só o início que o cliente disser vale.
  def inicio
    return @do_cliente['inicio'] if partidas_diferentes?

    @inicio ||= @do_cliente['inicio'] || dia(@lido['inicio']) || assinatura
  end

  def partidas_diferentes?
    @lido['prazos_do_contrato'].to_a.pluck('conta_de').uniq.many?
  end

  # O início que o cliente disse refaz o fim: o do documento partia de outra data. Com prazos que não se comparam, a data escrita numa
  # parte pode ser a do mais curto: vale só a do cliente.
  def fim
    return @do_cliente['fim'] if sem_comparar?

    @fim ||= @do_cliente['fim'] || (do_prazo if @do_cliente['inicio']) || dia(@lido['fim']) || do_prazo
  end

  def sem_comparar?
    @lido['prazo_do_contrato'].to_h['sem_comparar'] == true
  end

  def do_prazo
    somar(inicio, vigencia) if inicio && vigencia
  end

  def fim_invertido?
    fim && inicio && fim <= inicio
  end

  def fim_antes_do_inicio
    format(FIM_ANTES_DO_INICIO, fim: escrito(fim), inicio: escrito(inicio))
  end

  # O prazo só da execução acaba antes do contrato, e o do aditivo conta do fim anterior: com eles a garantia sairia curta. Com prazos
  # que discordam e não se comparam (`sem_comparar`), só o cliente diz o fim. Os que se comparam: vale o que acaba mais tarde, contado
  # do início de agora, que pode ser o que o cliente disse.
  def vigencia
    return @vigencia if defined?(@vigencia)

    prazo = @lido['prazo_do_contrato'].to_h
    @vigencia = (mais_longo || prazo if prazo.present? && !prazo['so_execucao'] && !sem_comparar? && @lido['tipo'] != 'aditivo')
  end

  def mais_longo
    @lido['prazos_do_contrato']&.max_by { |prazo| somar(inicio, prazo) || inicio } if inicio
  end

  # A data do contrato assinado, quando o prazo conta da assinatura.
  def assinatura
    dia(@lido['data_do_documento']) if self.class.da_assinatura?(@lido)
  end

  # Com a data de partida, a conta só não sai pelo prazo: dia útil, por exemplo.
  def falta_o_inicio
    inicio ? FALTA_A_DATA : FALTA_O_INICIO
  end

  def falta_para_o_fim
    return FALTA_A_DATA if fim

    vigencia && NOMES.key?(vigencia['unidade']) && inicio.nil? ? FALTA_O_INICIO : FALTA_O_FIM
  end

  def somar(data, prazo)
    self.class.somar(data, prazo)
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
