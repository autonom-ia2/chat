# A CONFERÊNCIA DO QUE O MODELO LEU NO EDITAL (#3967), sem IA: junta as partes, confere o CNPJ, acha no texto a frase citada (com a
# página certa) e faz a conta do percentual. A frase que não está no documento sai com `conferido` false, e o agente confirma com o
# cliente antes de usar, e o número que não está na própria frase também. O que o portal das licitações informa vale mais que a
# leitura. O aviso e as garantias vêm na frente: na ligação, a resposta que demora chega cortada.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Conferencia
  Parametro = Autonomia::FerramentasProntas::Parametro

  LISTAS = %w[garantias lotes].freeze
  MAX_ITENS = { 'garantias' => 6, 'lotes' => 10 }.freeze
  # O que muda a cotação: partes do documento que discordam nisto vão para o cliente decidir.
  DECISIVOS = { 'valor_do_documento' => 'o valor do edital ou do contrato', 'documento_de_quem_pede' => 'o CNPJ de quem pede',
                'numero_do_documento' => 'o número do documento', 'data_do_documento' => 'a data do documento' }.freeze
  MAX_TRECHO = 300
  CPF = 11
  MAX_TEXTO = 600
  DINHEIRO = %w[percentual valor].freeze
  # Menos letras que isto casaria com qualquer página.
  MINIMO_DO_TRECHO = 15
  PARTICIPAR = 'participar_da_licitacao'.freeze
  INCOMPLETA = 'Uma parte do documento ficou sem leitura: não diga que ele não pede garantia. Antes de cotar, confirme com o cliente o ' \
               'valor e o prazo da garantia, ou peça só a página que fala dela.'.freeze
  SEM_GARANTIA = 'Não achei no documento nenhuma exigência de garantia. Diga isso ao cliente e pergunte se a exigência veio em outro ' \
                 'arquivo.'.freeze
  A_CONFIRMAR = 'A garantia com conferido false não foi achada palavra por palavra no texto: confirme o valor e o prazo com o cliente.'.freeze
  DIVERGE = 'O documento traz mais de uma informação para %<campos>s: confirme com o cliente qual vale antes de cotar.'.freeze
  MAIS_LOTES = 'A licitação tem %<total>d lotes e aqui estão os dez primeiros: pergunte de quais ele vai participar e o valor do que faltar.'.freeze

  def initialize(partes, arquivos:, oficial: {}, incompleta: false)
    @partes = partes
    @arquivos = arquivos
    @oficial = oficial.compact
    @incompleta = incompleta
  end

  def dados
    lido = campos.merge(@oficial)
    lido['garantias'] = itens('garantias').map { |item| garantia(item, lido) }
    lido['lotes'] = lotes(lido)
    { 'observacao' => observacao(lido['garantias']), **lido.slice('garantias', 'lotes'), **lido }
      .reject { |campo, valor| valor.nil? || (valor == [] && campo != 'garantias') }
  end

  private

  # Cada campo, da primeira parte que o trouxe.
  def campos
    @partes.flat_map(&:keys).uniq.without(*LISTAS).index_with { |campo| lidos(campo).first }
  end

  def lidos(campo)
    @partes.map { |parte| campo == 'documento_de_quem_pede' ? documento(parte[campo]) : curto(parte[campo]) }.uniq.compact
  end

  def divergentes
    DECISIVOS.except(*@oficial.keys).select { |campo, _nome| lidos(campo).many? }.values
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

  def garantia(item, lido)
    arquivo, pagina = onde(item)
    limpo = item.except('arquivo', 'trecho', 'valor').transform_values { |valor| curto(valor) }
    limpo.merge('trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'pagina' => pagina || item['pagina'],
                'conferido' => !pagina.nil? && no_trecho?(item),
                'arquivo' => (arquivo || @arquivos[item['arquivo'].to_i - 1])&.nome,
                'valor_da_garantia' => item['valor'] || do_percentual(item, lido)).compact
  end

  # O percentual sobre o valor do próprio documento, arredondado para cima no centavo. A garantia do contrato num edital é sobre o
  # preço que a empresa ainda vai oferecer: sem conta. Licitação em lotes: a conta vai em cada lote.
  def do_percentual(item, lido)
    return if itens('lotes').any? || !sobre_o_documento?(item, lido)

    conta(item['percentual'], lido['valor_do_documento'])
  end

  def sobre_o_documento?(item, lido)
    item['exigida'] && item['percentual_sobre'] == (lido['tipo'] == 'contrato' ? 'valor_do_contrato' : 'valor_estimado')
  end

  def conta(percentual, valor)
    return unless percentual && valor.to_f.positive?

    (BigDecimal(valor.to_s) * BigDecimal(percentual.to_s) / 100).ceil(2).to_f
  end

  # Cada lote pode ter o seu percentual: com mais de um no documento, não há conta.
  def lotes(lido)
    percentuais = itens('garantias').select { |item| item['para'] == PARTICIPAR && sobre_o_documento?(item, lido) }.pluck('percentual').uniq
    itens('lotes').map do |lote|
      { 'nome' => curto(lote['nome']), 'valor' => lote['valor'],
        'valor_da_garantia' => (conta(percentuais.first, lote['valor']) if percentuais.one?) }.compact
    end
  end

  def observacao(garantias)
    avisos = []
    avisos << INCOMPLETA if @incompleta
    avisos << SEM_GARANTIA if garantias.empty? && !@incompleta
    avisos << A_CONFIRMAR if garantias.any? { |item| !item['conferido'] }
    [*avisos, *das_partes].join(' ').presence
  end

  def das_partes
    total = todos('lotes').size
    [(format(DIVERGE, campos: divergentes.join(', ')) if divergentes.any?),
     (format(MAIS_LOTES, total: total) if total > MAX_ITENS['lotes'])].compact
  end

  # -> [arquivo, página] em que o trecho está, começando pela página que o modelo disse; nil quando não está em nenhuma.
  def onde(item)
    trecho = comparavel(item['trecho']).delete_suffix('.')
    return if trecho.length < MINIMO_DO_TRECHO

    dita = [item['arquivo'].to_i - 1, item['pagina'].to_i - 1]
    achada = textos.key?(dita) && textos[dita].include?(trecho) ? dita : textos.find { |_onde, texto| texto.include?(trecho) }&.first
    achada && [@arquivos[achada.first], achada.last + 1]
  end

  # O percentual e o valor estão escritos na própria frase? Ela pode existir e o número ser outro.
  def no_trecho?(item)
    escritos = item['trecho'].to_s.tr('^0-9.,', ' ').split.map { |numero| em_reais(numero) }
    DINHEIRO.all? { |campo| item[campo].nil? || escritos.include?(item[campo].to_f) }
  end

  # "1.234,50", "2.500" e "2.5": o ponto separa milhar quando há vírgula ou três números depois dele.
  def em_reais(numero)
    numero = numero.delete_suffix('.').delete_suffix(',')
    milhar = numero.include?(',') || numero.split('.').last.to_s.length == 3
    (milhar ? numero.delete('.').tr(',', '.') : numero).to_f
  end

  def textos
    @textos ||= @arquivos.each_with_index.flat_map do |arquivo, indice|
      arquivo.paginas.each_with_index.map { |texto, pagina| [[indice, pagina], comparavel(texto)] }
    end.to_h
  end

  # Letras, números e a vírgula ou o ponto deles ("1,0%" não é "10%"), sem acento: a quebra de linha e o hífen do PDF não contam.
  def comparavel(texto)
    texto.to_s.unicode_normalize(:nfd).downcase.delete('^a-z0-9.,')
  end
end
