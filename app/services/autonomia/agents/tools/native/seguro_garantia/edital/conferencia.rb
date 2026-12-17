# A CONFERÊNCIA DO QUE O MODELO LEU NO EDITAL (#3967), sem IA: junta as partes, confere o CNPJ, acha no texto a frase citada (`NoTexto`,
# com a página certa) e faz a conta do percentual. A frase que não está no documento sai com `conferido` false, e o agente confirma com o
# cliente antes de usar, e o número que não está na própria frase também. O que o portal das licitações informa vale mais que a
# leitura. O aviso e as garantias vêm na frente: na ligação, a resposta que demora chega cortada.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Conferencia
  Parametro = Autonomia::FerramentasProntas::Parametro
  Dinheiro = Autonomia::Agents::Tools::Native::SeguroViagem::Dinheiro
  Formato = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Formato

  MAX_ITENS = { 'garantias' => 6, 'lotes' => 10, 'outros_numeros' => 6, 'atencao' => 6 }.freeze
  LISTAS = MAX_ITENS.keys.freeze
  DOCUMENTOS = %w[documento_de_quem_pede documento_da_contratada].freeze
  # O que muda a cotação: partes do documento que discordam nisto vão para o cliente decidir.
  DECISIVOS = { 'valor_do_documento' => 'o valor do edital ou do contrato', 'documento_de_quem_pede' => 'o CNPJ de quem pede',
                'numero_do_documento' => 'o número do documento', 'data_do_documento' => 'a data do documento',
                'inicio' => 'o início do contrato', 'fim' => 'o fim do contrato' }.freeze
  PRAZO_DO_CONTRATO = 'o prazo do contrato'.freeze
  PRAZO_DA_GARANTIA = 'até quando a garantia precisa valer'.freeze
  # As datas que entram na conta da data final da garantia (`Edital::Prazo`).
  DATAS = { 'inicio' => 'o início do contrato', 'fim' => 'o fim do contrato', 'data_do_documento' => 'a data do documento',
            'entrega_ate' => 'a entrega da proposta' }.freeze
  SE_EXIGE = 'se a garantia é mesmo exigida'.freeze
  MAX_TRECHO = 300
  CPF = 11
  MAX_TEXTO = 600
  PARTICIPAR = 'participar_da_licitacao'.freeze
  INCOMPLETA = 'Uma parte do documento ficou sem leitura: não diga que ele não pede garantia. Antes de cotar, confirme com o cliente o ' \
               'valor e o prazo da garantia, ou peça só a página que fala dela.'.freeze
  SEM_GARANTIA = 'Não achei no documento nenhuma exigência de garantia. Diga isso ao cliente e pergunte se a exigência veio em outro ' \
                 'arquivo.'.freeze
  PRAZO_A_CONFIRMAR = 'O prazo do contrato não foi achado palavra por palavra no texto: confirme com o cliente até quando o contrato vale.'.freeze
  DATA_A_CONFIRMAR = 'Não achei estas datas escritas no texto: confirme com o cliente antes de usar (%<datas>s).'.freeze
  SO_EXECUCAO = 'O documento traz só o prazo de execução, e a garantia acompanha a vigência do contrato, que costuma ser maior: pergunte a ' \
                'vigência ao cliente.'.freeze
  A_CONFIRMAR = 'A garantia com conferido false não foi achada palavra por palavra no texto: confirme o valor e o prazo com o cliente.'.freeze
  DIVERGE = 'O documento traz mais de uma informação, e o cliente precisa dizer qual vale antes de cotar: %<campos>s.'.freeze
  MAIS_LOTES = 'A licitação tem %<total>d lotes e aqui estão os dez primeiros: pergunte de quais ele vai participar e o valor do que faltar.'.freeze

  def initialize(partes, arquivos:, oficial: {}, incompleta: false)
    @partes = partes
    @arquivos = arquivos
    @oficial = oficial.compact
    @incompleta = incompleta
    @texto = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::NoTexto.new(arquivos)
  end

  def dados
    lido = campos.merge(@oficial)
    lido['garantias'] = garantias(lido).first(MAX_ITENS['garantias']).map { |item| garantia(com_o_prazo(item), lido) }
    lido['lotes'] = lotes(lido)
    lido.merge!('outros_numeros' => itens('outros_numeros'), 'atencao' => itens('atencao').map { |item| atencao(item) },
                'prazo_do_contrato' => prazo_lido(do_contrato.first))
    { 'observacao' => observacao(lido), **lido.slice('garantias', 'atencao', 'lotes'), **lido }
      .reject { |campo, valor| valor.nil? || (valor == [] && campo != 'garantias') }
  end

  private

  # Cada campo, da primeira parte que o trouxe.
  def campos
    @partes.flat_map(&:keys).uniq.without(*LISTAS).index_with { |campo| lidos(campo).first }
  end

  def lidos(campo)
    @partes.map { |parte| DOCUMENTOS.include?(campo) ? documento(parte[campo]) : curto(parte[campo]) }.uniq.compact
  end

  # -> ["o valor do edital ou do contrato (R$ 240.000,00 ou R$ 500.000,00)", …]
  def divergentes
    DECISIVOS.except(*@oficial.keys).filter_map do |campo, nome|
      valores = lidos(campo).map { |valor| campo == 'valor_do_documento' ? Dinheiro.brl(valor) : valor }
      "#{nome} (#{valores.join(' ou ')})" if valores.many?
    end
  end

  # O CNPJ; no processo trabalhista, quem moveu a ação pode ser uma pessoa (CPF). O que não confere sai.
  def documento(valor)
    digitos = valor.to_s.delete('^0-9')
    Parametro.cnpj(valor) || (digitos if digitos.length == CPF && Autonomia::FerramentasProntas::Fontes::Cpf.valido?(digitos))
  end

  def curto(valor)
    valor.is_a?(String) ? valor.squish.first(MAX_TEXTO).presence : valor
  end

  def itens(lista)
    todos(lista).first(MAX_ITENS.fetch(lista))
  end

  def todos(lista)
    @partes.flat_map { |parte| Array(parte[lista]) }.uniq
  end

  # As que entram na conta dos lotes vêm primeiro: a que fica fora da resposta não seria conferida. Antes delas, uma das que dispensam
  # o que outra exige (numa retificação, ela desfaz as outras), uma das que não aceitam seguro, que impede a cotação, e uma dispensada.
  def garantias(lido)
    impede = todos('garantias').select { |item| item['aceita_seguro'] == false }
    livre = todos('garantias').reject { |item| item['exigida'] }
    dispensas.first(1) | impede.first(1) | livre.first(1) | todos('garantias').partition { |item| do_lote?(item, lido) }.flatten(1)
  end

  # A garantia dispensada num ponto do documento e exigida em outro.
  def dispensas
    exigidas, dispensadas = todos('garantias').partition { |item| item['exigida'] }
    dispensadas.select { |item| exigidas.pluck('para').include?(item['para']) }
  end

  def do_lote?(item, lido)
    item['para'] == PARTICIPAR && sobre_o_documento?(item, lido)
  end

  def garantia(item, lido)
    prazo = prazo_lido(item['prazo'])
    limpo = item.except('arquivo', 'trecho', 'valor').transform_values { |valor| curto(valor) }
    limpo.merge(citado(item), 'prazo' => prazo, 'conferido' => conferida?(item, prazo),
                              'valor_da_garantia' => item['valor'] || do_percentual(item, lido)).compact
  end

  # O quadro-resumo diz o valor e a cláusula diz até quando: a mesma garantia em dois pontos do documento leva o prazo nos dois.
  def com_o_prazo(item)
    return item unless sem_prazo?(item)

    outra = todos('garantias').find { |candidata| candidata['exigida'] && candidata['para'] == item['para'] && !sem_prazo?(candidata) }
    item.merge(outra.to_h.slice('prazo', 'validade', 'valida_ate', 'acompanha_o_contrato'))
  end

  def sem_prazo?(item)
    item.values_at('prazo', 'valida_ate').none? && item['validade'].blank?
  end

  def conferida?(item, prazo)
    data = item['valida_ate']
    prazo.to_h['conferido'] != false && (data.nil? || @texto.data?(data)) && @texto.em_reais?(item['valor_da_base']) && @texto.conferido?(item)
  end

  def atencao(item)
    { 'o_que' => item['o_que'], 'para' => item['para'], **citado(item), 'conferido' => !@texto.onde(item).nil? }.compact
  end

  def citado(item)
    arquivo, pagina = @texto.onde(item)
    { 'trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'pagina' => pagina || item['pagina'],
      'arquivo' => (arquivo || @arquivos[item['arquivo'].to_i - 1])&.nome }
  end

  # O prazo em número, conferido quando a frase está no documento e traz esse número. A conta da data final é do `Edital::Prazo`.
  def prazo_lido(item)
    return if item.nil?

    item.merge('trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'conferido' => @texto.prazo?(item))
  end

  # O percentual sobre o valor do próprio documento, ou sobre a base escrita nele, arredondado para cima no centavo. A garantia do
  # contrato num edital é sobre o preço que a empresa ainda vai oferecer: sem conta. Licitação em lotes: a conta vai em cada lote.
  def do_percentual(item, lido)
    return if itens('lotes').any? || !item['exigida']

    conta(item['percentual'], sobre_o_documento?(item, lido) ? lido['valor_do_documento'] : item['valor_da_base'])
  end

  def sobre_o_documento?(item, lido)
    esperado = antes_do_contrato?(lido) ? 'valor_estimado' : 'valor_do_contrato'
    item['exigida'] && (item['percentual_sobre'] == esperado || (lido['tipo'] == 'outro' && item['percentual_sobre'] == 'valor_estimado'))
  end

  def antes_do_contrato?(lido)
    Formato::ANTES_DO_CONTRATO.include?(lido['tipo'])
  end

  def conta(percentual, valor)
    return unless percentual && valor.to_f.positive?

    (BigDecimal(valor.to_s) * BigDecimal(percentual.to_s) / 100).ceil(2).to_f
  end

  # Cada lote pode ter o seu percentual: com mais de um no documento, não há conta.
  def lotes(lido)
    percentuais = todos('garantias').select { |item| do_lote?(item, lido) }.pluck('percentual').uniq
    itens('lotes').map do |lote|
      { 'nome' => curto(lote['nome']), 'valor' => lote['valor'],
        'valor_da_garantia' => (conta(percentuais.first, lote['valor']) if percentuais.one?) }.compact
    end
  end

  def observacao(lido)
    garantias = lido['garantias']
    avisos = [*do_prazo(lido), *das_datas(lido)]
    avisos << INCOMPLETA if @incompleta
    avisos << SEM_GARANTIA if garantias.empty? && !@incompleta
    avisos << A_CONFIRMAR if garantias.any? { |item| !item['conferido'] }
    [*avisos, *das_partes].join(' ').presence
  end

  # Quem ainda vai participar da licitação não precisa saber até quando vai o contrato.
  def do_prazo(lido)
    prazo = lido['prazo_do_contrato']
    return [] if prazo.nil? || antes_do_contrato?(lido)

    [(PRAZO_A_CONFIRMAR unless prazo['conferido']), (SO_EXECUCAO if prazo['so_execucao'])].compact
  end

  # A do portal das licitações não precisa estar no texto.
  def das_datas(lido)
    soltas = DATAS.except(*@oficial.keys).select { |campo, _nome| lido[campo] && !@texto.data?(lido[campo]) }
    return [] if soltas.empty?

    [format(DATA_A_CONFIRMAR, datas: soltas.map { |campo, nome| "#{nome}: #{lido[campo]}" }.join('; '))]
  end

  # Os prazos de contrato que as partes trouxeram: a vigência, e o só de execução quando nenhuma a trouxe.
  def do_contrato
    prazos = @partes.pluck('prazo_do_contrato').compact
    prazos.reject { |prazo| prazo['so_execucao'] }.presence || prazos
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

  def das_partes
    total = todos('lotes').size
    discordam = [*divergentes, *prazos_que_discordam, *(SE_EXIGE if dispensas.any?)]
    [(format(DIVERGE, campos: discordam.join('; ')) if discordam.any?),
     (format(MAIS_LOTES, total: total) if total > MAX_ITENS['lotes'])].compact
  end
end
