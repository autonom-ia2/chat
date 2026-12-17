# O PEDIDO DE `cotar_seguro_garantia` (#3967): lê os parâmetros como o modelo mandou e confere a forma de cada um, sem chamar
# nada de fora. Texto vazio vale como ausente. Nada aqui interpreta o que o cliente escreveu: o modelo preenche campos, e o
# servidor confere contra listas, datas e números.
class Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Parametro = Autonomia::FerramentasProntas::Parametro
  Cpf = Autonomia::FerramentasProntas::Fontes::Cpf
  Corpo = Autonomia::Seguradoras::Akad::PedidoDeCotacao

  MODALIDADES = %w[licitante executante recursal].freeze
  TIPOS_DE_CONTRATO = Corpo::TIPOS_DE_CONTRATO.keys.freeze
  RECURSOS = Corpo::RECURSOS.keys.freeze
  ANOS = Corpo::ANOS.keys.freeze
  ANOS_PADRAO = 3
  CPF = 11
  CEP = 8
  TETO_DO_DOCUMENTO = BigDecimal('0.3')
  # A garantia de licitação vale no mínimo 90 dias nesta seguradora.
  DIAS_DA_LICITACAO = 90
  DA_PESSOA = %w[nome_de_quem_pede cep_de_quem_pede numero_de_quem_pede].freeze
  # O que cada modalidade exige além do que todas exigem, na ordem em que o cliente encontra no documento.
  DE_TODAS = %w[cnpj_da_empresa documento_de_quem_pede numero_do_documento valor_da_garantia inicio].freeze
  OPCIONAIS = %w[outra_garantia].freeze
  DE_CADA = {
    'licitante' => %w[valor_do_documento data_do_documento objeto fim],
    'executante' => %w[valor_do_documento data_do_documento objeto tipo_de_contrato cobertura_trabalhista fim],
    'recursal' => %w[recurso tribunal anos]
  }.freeze

  # -> o documento da empresa, só com letras e dígitos, ou nil. Em homologação a única empresa com crédito é a de teste, que tem
  # um documento de 11 dígitos: ela passa quando o ambiente a informa.
  def self.documento_da_empresa(valor)
    teste = ENV.fetch('AKAD_EMPRESA_DE_TESTE', '').delete('^0-9')
    return teste if teste.present? && valor.to_s.delete('^0-9') == teste

    Parametro.cnpj(valor)
  end

  def initialize(params)
    @params = params.to_h
  end

  def modalidade
    texto('modalidade')
  end

  # -> os nomes de parâmetro que faltam ou vieram fora do formato.
  def faltando
    return %w[modalidade] unless MODALIDADES.include?(modalidade)

    exigidos = DE_TODAS + DE_CADA.fetch(modalidade)
    exigidos += DA_PESSOA if pessoa?
    faltam = exigidos.select { |campo| garantia_lida[campo].nil? }
    faltam << 'fim' if periodo_invertido?
    faltam
  end

  # Passou do teto da seguradora sobre o valor do edital ou do contrato? Só com os dois valores.
  def acima_do_teto?
    documento = garantia_lida['valor_do_documento']
    modalidade != 'recursal' && garantia_lida['valor_da_garantia'] > documento * TETO_DO_DOCUMENTO
  end

  # Quem pede é uma pessoa? Só no recursal: órgão e empresa têm CNPJ.
  def pessoa?
    garantia_lida['documento_de_quem_pede'].present? && documento_de_pessoa?
  end

  # Os dados conferidos, com datas e números de verdade. A licitação com prazo menor que o mínimo sai com o mínimo.
  def garantia
    @garantia ||= garantia_lida.merge('fim' => fim_da_vigencia)
  end

  def estendida?
    garantia['fim'] != garantia_lida['fim'] && modalidade == 'licitante'
  end

  # Quanto a apólice cobre: no recursal, o depósito mais os 30% que a Justiça do Trabalho exige.
  def valor_segurado
    acrescimo = modalidade == 'recursal' ? BigDecimal(Corpo::ACRESCIMO_DO_RECURSAL) / 100 : 0
    garantia['valor_da_garantia'] * (1 + acrescimo)
  end

  # O que muda a cotação, para o mesmo pedido não cotar de novo.
  def canonico
    garantia.transform_values(&:to_s)
  end

  # O que faz duas cotações serem a MESMA garantia, mesmo com preço, prazo ou valor diferentes.
  def identidade
    { 'modalidade' => modalidade, 'empresa' => garantia['cnpj_da_empresa'], 'quem_pede' => garantia['documento_de_quem_pede'],
      'numero' => numero_comparavel(garantia['numero_do_documento']), 'recurso' => garantia['recurso'].to_s,
      'outra' => outra_comparavel }
  end

  # O que vai escrito na apólice. Dois lotes do mesmo edital podem ter todos os outros dados iguais: o lote precisa estar no objeto,
  # para o cliente e quem recebe a garantia saberem de qual ela é. Uma palavra só ("A") não conta como escrita: ela pode ser outra coisa.
  def objeto
    outra = garantia['outra_garantia']
    return garantia['objeto'] if outra.nil? || (outra.include?(' ') && palavras(garantia['objeto']).include?(palavras(outra)))

    "#{outra}: #{garantia['objeto']}"
  end

  private

  def garantia_lida
    @garantia_lida ||= { 'modalidade' => modalidade, 'cnpj_da_empresa' => self.class.documento_da_empresa(@params['cnpj_da_empresa']),
                         'documento_de_quem_pede' => documento_de_quem_pede, 'cep_de_quem_pede' => cep,
                         'numero_de_quem_pede' => texto('numero_de_quem_pede'), 'nome_de_quem_pede' => texto('nome_de_quem_pede'),
                         'numero_do_documento' => texto('numero_do_documento'), 'objeto' => texto('objeto'), 'tribunal' => texto('tribunal'),
                         'outra_garantia' => texto('outra_garantia') }
                       .merge(valores, datas, escolhas).to_h { |campo, valor| [campo, (valor if da_modalidade.include?(campo))] }
  end

  # O campo de outra modalidade que o modelo mandou a mais não vale: ele mudaria a identidade da garantia, e com ela a trava que
  # impede a segunda apólice.
  def da_modalidade
    @da_modalidade ||= %w[modalidade] + DE_TODAS + OPCIONAIS + DE_CADA.fetch(modalidade, []) + (documento_de_pessoa? ? DA_PESSOA : [])
  end

  def valores
    { 'valor_da_garantia' => dinheiro('valor_da_garantia'), 'valor_do_documento' => dinheiro('valor_do_documento') }
  end

  def datas
    %w[data_do_documento inicio fim].index_with { |campo| data(campo) }
  end

  def escolhas
    { 'tipo_de_contrato' => da_lista('tipo_de_contrato', TIPOS_DE_CONTRATO), 'recurso' => da_lista('recurso', RECURSOS),
      'cobertura_trabalhista' => booleano('cobertura_trabalhista'), 'anos' => anos }
  end

  def fim_da_vigencia
    inicio = garantia_lida['inicio']
    return inicio.next_year(garantia_lida['anos']) if modalidade == 'recursal'
    return garantia_lida['fim'] unless modalidade == 'licitante'

    [garantia_lida['fim'], inicio + DIAS_DA_LICITACAO].max
  end

  def periodo_invertido?
    inicio, fim = garantia_lida.values_at('inicio', 'fim')
    modalidade != 'recursal' && inicio && fim && fim <= inicio
  end

  def documento_de_quem_pede
    digitos = digitos_de_quem_pede
    return digitos if documento_de_pessoa? && Cpf.valido?(digitos)

    Parametro.cnpj(@params['documento_de_quem_pede'])
  end

  def documento_de_pessoa?
    documento = @params['documento_de_quem_pede'].to_s.upcase.delete('^A-Z0-9')
    modalidade == 'recursal' && documento == digitos_de_quem_pede && documento.length == CPF
  end

  def digitos_de_quem_pede
    @params['documento_de_quem_pede'].to_s.delete('^0-9')
  end

  def cep
    digitos = @params['cep_de_quem_pede'].to_s.delete('^0-9')
    digitos if digitos.length == CEP
  end

  def anos
    return ANOS_PADRAO if @params['anos'].blank?

    numero = Integer(@params['anos'].to_s, 10, exception: false)
    numero if ANOS.include?(numero)
  end

  def dinheiro(campo)
    valor = BigDecimal(@params[campo].to_s, exception: false)
    valor.round(2) if valor&.finite? && valor.positive?
  end

  def data(campo)
    Date.strptime(@params[campo].to_s.strip, '%Y-%m-%d')
  rescue Date::Error
    nil
  end

  def booleano(campo)
    case @params[campo]
    when true, 'true' then true
    when false, 'false' then false
    end
  end

  def da_lista(campo, lista)
    valor = texto(campo)
    valor if lista.include?(valor)
  end

  def texto(campo)
    @params[campo].to_s.squish.presence
  end

  # " lote 2 pintura ": os espaços das pontas deixam "lote 1" fora de "lote 10".
  def palavras(valor)
    " #{valor.to_s.downcase.tr('^a-z0-9à-ÿ', ' ').squish} "
  end

  # "lote 2", "Lote 02" e "Lote nº 2" são o mesmo; "lote 1A" e "lote 1 B", não. Contam os pedaços com número e as letras soltas; sem
  # nenhum, tudo.
  def outra_comparavel
    pedacos = garantia['outra_garantia'].to_s.upcase.tr('ºª°.:,/-', ' ').split.map { |pedaco| pedaco.delete('^A-Z0-9') }.compact_blank
    (marcas(pedacos).presence || pedacos).map { |pedaco| pedaco.each_char.drop_while { |letra| letra == '0' }.join }.join
  end

  # O "N" logo antes de um número é o de "nº"; depois dele, é do nome ("1 N").
  def marcas(pedacos)
    pedacos.each_cons(2).filter_map { |pedaco, seguinte| pedaco if marca?(pedaco) && !(pedaco == 'N' && com_numero?(seguinte)) } +
      pedacos.last(1).select { |pedaco| marca?(pedaco) }
  end

  def marca?(pedaco)
    pedaco.length == 1 || com_numero?(pedaco)
  end

  def com_numero?(pedaco)
    pedaco.count('0-9').positive?
  end

  # "Pregão 012/2026" e "12/2026" são o mesmo documento: havendo números, só eles contam.
  def numero_comparavel(valor)
    digitos = valor.to_s.delete('^0-9').each_char.drop_while { |digito| digito == '0' }.join
    digitos.presence || valor.to_s.upcase.delete('^A-Z')
  end
end
