# A CONFERÊNCIA DO QUE O MODELO LEU NO EDITAL (#3967), sem IA: junta as partes, confere o CNPJ, acha no texto a frase citada (`NoTexto`,
# com a página certa) e faz a conta do percentual. A frase que não está no documento sai com `conferido` false, e o agente confirma com o
# cliente antes de usar, e o número que não está na própria frase também. O que o portal das licitações informa vale mais que a
# leitura. O aviso e as garantias vêm na frente: na ligação, a resposta que demora chega cortada.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Conferencia
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::AvisosDoPrazo

  Parametro = Autonomia::FerramentasProntas::Parametro
  Dinheiro = Autonomia::Agents::Tools::Native::SeguroViagem::Dinheiro
  Formato = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Formato

  MAX_ITENS = { 'garantias' => 6, 'lotes' => 10, 'outros_contratantes' => 6, 'outros_numeros' => 6, 'atencao' => 6 }.freeze
  LISTAS = MAX_ITENS.keys.freeze
  DOCUMENTOS = %w[documento_de_quem_pede documento_da_contratada].freeze
  # O que muda a cotação: partes do documento que discordam nisto vão para o cliente decidir.
  DECISIVOS = { 'valor_do_documento' => 'o valor do edital ou do contrato', 'documento_de_quem_pede' => 'o CNPJ de quem pede',
                'documento_da_contratada' => 'o CNPJ da contratada',
                'numero_do_documento' => 'o número do documento', 'data_do_documento' => 'a data do documento',
                'inicio' => 'o início do contrato', 'fim' => 'o fim do contrato' }.freeze
  # Uma parte diz que não e o anexo diz que sim: a exigência não pode sumir.
  COBERTURAS = %w[cobertura_de_multas cobertura_trabalhista].freeze
  # Na frente: a resposta comprida chega cortada ao modelo.
  NA_FRENTE = [*COBERTURAS, 'garantias', 'atencao', 'lotes'].freeze
  SE_EXIGE = 'se a garantia é mesmo exigida'.freeze
  MAX_TRECHO = 300
  CPF = 11
  MAX_TEXTO = 600
  PARTICIPAR = 'participar_da_licitacao'.freeze
  INCOMPLETA = 'Uma parte do documento ficou sem leitura: não diga que ele não pede garantia. Antes de cotar, confirme com o cliente o ' \
               'valor e o prazo da garantia, ou peça só a página que fala dela.'.freeze
  SEM_GARANTIA = 'Não achei no documento nenhuma exigência de garantia. Diga isso ao cliente e pergunte se a exigência veio em outro ' \
                 'arquivo.'.freeze
  # Na frente de tudo (#3991): a garantia que o documento só aceita em fiança bancária, caução ou título não se cota.
  SEM_SEGURO = 'O documento não aceita seguro garantia para %<garantias>s: só outra forma, como fiança bancária ou caução. Diga isso ao ' \
               'cliente em uma frase, com a página, não cote essa garantia e passe para a equipe.'.freeze
  NOMES = { 'participar_da_licitacao' => 'a garantia da licitação', 'assinar_o_contrato' => 'a garantia do contrato',
            'adiantamento' => 'a garantia do adiantamento', 'adicional_por_preco_baixo' => 'a garantia adicional', 'outra' => 'uma das garantias',
            'manutencao' => 'a de manutenção', 'recurso_trabalhista' => 'o depósito do recurso', 'processo_judicial' => 'a do processo' }.freeze
  A_CONFIRMAR = 'A garantia com conferido false não foi achada palavra por palavra no texto: confirme o valor e o prazo com o cliente.'.freeze
  DIVERGE = 'O documento traz mais de uma informação, e o cliente precisa dizer qual vale: %<campos>s. Ele não sabe: siga a 4.4 da instrução.'.freeze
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
    lido.merge!(listas, 'prazo_do_contrato' => prazo_lido(mais_longo(do_contrato, lido['data_do_documento'])),
                        'prazos_do_contrato' => prazos_que_valem)
    lido['a_confirmar'] = a_confirmar(lido)
    { 'observacao' => observacao(lido), **lido.slice(*NA_FRENTE), **lido }
      .reject { |campo, valor| valor.nil? || (valor == [] && campo != 'garantias') }
  end

  private

  # Cada campo, da primeira parte que o trouxe.
  def campos
    @partes.flat_map(&:keys).uniq.without(*LISTAS).index_with do |campo|
      (COBERTURAS.include?(campo) && lidos(campo).include?(true)) || lidos(campo).first
    end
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

  def listas
    { 'outros_numeros' => itens('outros_numeros'), 'atencao' => itens('atencao').map { |item| atencao(item) },
      'outros_contratantes' => itens('outros_contratantes').map { |outro| outro.merge('documento' => documento(outro['documento'])).compact } }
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
    arquivo ||= @arquivos[item['arquivo'].to_i - 1]
    { 'trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'pagina' => sem_paginas?(arquivo) ? nil : pagina || item['pagina'],
      'arquivo' => arquivo&.nome }
  end

  # O Word não tem página no arquivo (#3991): a parte em que a frase está não é a página que o cliente vê.
  def sem_paginas?(arquivo)
    arquivo.respond_to?(:sem_paginas?) && arquivo.sem_paginas?
  end

  # O prazo em número, com a página em que ele está, conferido quando a frase está no documento e traz esse número. A conta da data final
  # é do `Edital::Prazo`.
  def prazo_lido(item)
    return if item.nil?

    arquivo, pagina = @texto.onde(item)
    item.merge('trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'pagina' => (pagina unless sem_paginas?(arquivo)),
               'conferido' => !pagina.nil? && @texto.quantidade?(item)).compact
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
    avisos = []
    avisos << INCOMPLETA if @incompleta
    avisos << SEM_GARANTIA if sem_exigencia?(lido)
    avisos << A_CONFIRMAR if garantias.reject { |item| sem_seguro?(item) }.any? { |item| !item['conferido'] }
    [*sem_seguro(garantias), *avisos, *das_partes].join(' ').presence
  end

  # A peça de processo não exige garantia: quem pede é a empresa, para tirar a penhora ou não depositar (#4021).
  def sem_exigencia?(lido) = lido['garantias'].empty? && !@incompleta && Formato::DE_PROCESSO.exclude?(lido['tipo'])

  # A que não se cota não tem valor a confirmar com o cliente.
  def sem_seguro?(item)
    item['exigida'] && item['aceita_seguro'] == false
  end

  def sem_seguro(garantias)
    impedidas = garantias.select { |item| sem_seguro?(item) }
    format(SEM_SEGURO, garantias: nomes(impedidas)) if impedidas.any?
  end

  def nomes(garantias)
    garantias.map { |item| NOMES.fetch(item['para'], NOMES['outra']) }.uniq.to_sentence(two_words_connector: ' e ', last_word_connector: ' e ')
  end

  # Quem ainda vai participar da licitação não precisa saber até quando vai o contrato.
  def das_partes
    total = todos('lotes').size
    discordam = [*divergentes, *prazos_que_discordam, *(SE_EXIGE if dispensas.any?)]
    [(format(DIVERGE, campos: discordam.join('; ')) if discordam.any?),
     (format(MAIS_LOTES, total: total) if total > MAX_ITENS['lotes'])].compact
  end
end
