# A CONFERÊNCIA DO QUE O MODELO LEU NO EDITAL (#3967), sem IA: junta as partes, confere o CNPJ, acha no texto a frase citada (com a
# página certa) e faz a conta do percentual. A frase que não está no documento sai com `conferido` false, e o agente confirma com o
# cliente antes de usar. O que o portal das licitações informa vale mais que a leitura.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Conferencia
  Parametro = Autonomia::FerramentasProntas::Parametro

  LISTAS = %w[garantias lotes].freeze
  MAX_ITENS = { 'garantias' => 6, 'lotes' => 10 }.freeze
  MAX_TRECHO = 300
  CPF = 11
  MAX_TEXTO = 600
  DINHEIRO = %w[percentual valor].freeze
  # Menos letras que isto casaria com qualquer página.
  MINIMO_DO_TRECHO = 15
  PARTICIPAR = 'participar_da_licitacao'.freeze
  INCOMPLETA = 'O documento é muito grande e uma parte ficou sem leitura. Antes de cotar, confirme com o cliente o valor e o prazo da ' \
               'garantia, ou peça só a página que fala dela.'.freeze
  SEM_GARANTIA = 'Não achei no documento nenhuma exigência de garantia. Diga isso ao cliente e pergunte se a exigência veio em outro ' \
                 'arquivo.'.freeze
  A_CONFIRMAR = 'A garantia com conferido false não foi achada palavra por palavra no texto: confirme o valor e o prazo com o cliente.'.freeze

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
    lido['observacao'] = observacao(lido['garantias'])
    lido.reject { |_campo, valor| valor.nil? || valor == [] }.merge('garantias' => lido['garantias'])
  end

  private

  # Cada campo, da primeira parte que o trouxe.
  def campos
    @partes.flat_map(&:keys).uniq.without(*LISTAS).index_with do |campo|
      valor = @partes.lazy.map { |parte| parte[campo] }.find { |lido| !lido.nil? }
      campo == 'documento_de_quem_pede' ? documento(valor) : curto(valor)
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
    @partes.flat_map { |parte| Array(parte[lista]) }.uniq.first(MAX_ITENS.fetch(lista))
  end

  def garantia(item, lido)
    arquivo, pagina = onde(item)
    limpo = item.except('arquivo', 'trecho', 'valor').transform_values { |valor| curto(valor) }
    limpo.merge('trecho' => item['trecho'].to_s.squish.first(MAX_TRECHO), 'pagina' => pagina || item['pagina'], 'conferido' => !pagina.nil?,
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
    return unless percentual && valor

    (BigDecimal(valor.to_s) * BigDecimal(percentual.to_s) / 100).ceil(2).to_f
  end

  def lotes(lido)
    de_proposta = itens('garantias').find { |item| item['para'] == PARTICIPAR && sobre_o_documento?(item, lido) }
    itens('lotes').map do |lote|
      { 'nome' => curto(lote['nome']), 'valor' => lote['valor'],
        'valor_da_garantia' => de_proposta && conta(de_proposta['percentual'], lote['valor']) }.compact
    end
  end

  def observacao(garantias)
    avisos = []
    avisos << INCOMPLETA if @incompleta
    avisos << SEM_GARANTIA if garantias.empty? && !@incompleta
    avisos << A_CONFIRMAR if garantias.any? { |item| !item['conferido'] }
    avisos.join(' ').presence
  end

  # -> [arquivo, página] em que o trecho está, começando pela página que o modelo disse; nil quando não está em nenhuma.
  def onde(item)
    trecho = comparavel(item['trecho'])
    return if trecho.length < MINIMO_DO_TRECHO

    dita = [item['arquivo'].to_i - 1, item['pagina'].to_i - 1]
    achada = textos.key?(dita) && textos[dita].include?(trecho) ? dita : textos.find { |_onde, texto| texto.include?(trecho) }&.first
    achada && [@arquivos[achada.first], achada.last + 1]
  end

  def textos
    @textos ||= @arquivos.each_with_index.flat_map do |arquivo, indice|
      arquivo.paginas.each_with_index.map { |texto, pagina| [[indice, pagina], comparavel(texto)] }
    end.to_h
  end

  # Só letras e números, sem acento: a quebra de linha e o hífen do PDF não contam.
  def comparavel(texto)
    texto.to_s.unicode_normalize(:nfd).downcase.delete('^a-z0-9')
  end
end
