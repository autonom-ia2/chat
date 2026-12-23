# O PEDIDO DE `cotar_seguro_garantia` (#3967): lê os parâmetros como o modelo mandou e confere a forma de cada um, sem chamar
# nada de fora. Texto vazio vale como ausente. Nada aqui interpreta o que o cliente escreveu: o modelo preenche campos, e o
# servidor confere contra listas, datas e números.
class Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia
  include Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosDoPedido
  include Autonomia::Agents::Tools::Native::SeguroGarantia::GarantiaDoProcesso

  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Parametro = Autonomia::FerramentasProntas::Parametro
  Cpf = Autonomia::FerramentasProntas::Fontes::Cpf
  Corpo = Autonomia::Seguradoras::Akad::PedidoDeCotacao

  # As judiciais e o adiantamento entraram com a #4021.
  JUDICIAIS = Corpo::JUDICIAIS.keys.freeze
  MODALIDADES = (%w[licitante executante recursal adiantamento] + JUDICIAIS).freeze
  TIPOS_DE_CONTRATO = Corpo::TIPOS_DE_CONTRATO.keys.freeze
  RECURSOS = Corpo::RECURSOS.keys.freeze
  # O teto de 30% do valor do documento vale onde há edital ou contrato. Nos de contrato, o número muda e o contrato pode ter começado.
  COM_TETO = %w[licitante executante adiantamento].freeze
  DE_CONTRATO = %w[executante adiantamento].freeze
  CPF = 11
  CEP = 8
  TETO_DO_DOCUMENTO = BigDecimal('0.3')
  # A garantia de licitação vale no mínimo 90 dias nesta seguradora.
  DIAS_DA_LICITACAO = 90
  # O contrato que começou há mais que isto já está em andamento: a seguradora analisa a garantia caso a caso, e a equipe conduz (#3991).
  DIAS_DE_CONTRATO_COMECADO = 60
  # Dois anos: o maior tempo a mais que um contrato costuma pedir.
  MAX_DIAS_A_MAIS = 730
  DA_PESSOA = %w[nome_de_quem_pede cep_de_quem_pede numero_de_quem_pede].freeze
  # O que cada modalidade exige além do que todas exigem, na ordem em que o cliente encontra no documento.
  DE_TODAS = %w[cnpj_da_empresa documento_de_quem_pede numero_do_documento valor_da_garantia inicio].freeze
  OPCIONAIS = %w[outra_garantia exigencia_a_conferir].freeze
  OPCIONAIS_DO_CONTRATO = [*OPCIONAIS, 'cobertura_de_multas'].freeze
  # Campos novos (#3984, #4021): nulos, ficam fora da chave, e a cotação feita antes deles continua valendo.
  NOVOS = %w[exigencia_a_conferir cobertura_de_multas acao acrescimo cda tributo auto_de_infracao].freeze
  DE_CADA = {
    'licitante' => %w[valor_do_documento data_do_documento objeto fim],
    'executante' => %w[valor_do_documento data_do_documento objeto tipo_de_contrato cobertura_trabalhista fim],
    'recursal' => %w[recurso tribunal anos],
    'adiantamento' => %w[valor_do_documento data_do_documento objeto fim],
    'civel' => %w[acao tribunal acrescimo anos],
    'trabalhista' => %w[acao tribunal acrescimo anos],
    'execucao_fiscal' => %w[acao tribunal cda tributo acrescimo anos],
    'fiscal_antecipatoria' => %w[acao tributo acrescimo anos]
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
    faltam << 'documento_de_quem_pede' if mesma_empresa?
    faltam | supostos_proibidos
  end

  # Passou do teto da seguradora sobre o valor do edital ou do contrato? Só com os dois valores.
  def acima_do_teto?
    documento = garantia_lida['valor_do_documento']
    COM_TETO.include?(modalidade) && garantia_lida['valor_da_garantia'] > documento * TETO_DO_DOCUMENTO
  end

  # Quem pede é uma pessoa? Só nas de processo que admitem pessoa (`COM_PESSOA`): órgão e empresa têm CNPJ.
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

  # O que muda a cotação, para o mesmo pedido não cotar de novo. Os supostos e o número de antes também: a cotação repetida sem eles
  # emitiria sem a pergunta, ou sem ir para a equipe. Ausentes, ficam fora, como antes deles.
  def canonico
    marcas = { 'supostos' => supostos.keys.sort.join(',').presence, 'numero_anterior' => numero_anterior }
    garantia.reject { |campo, valor| NOVOS.include?(campo) && valor.nil? }.transform_values(&:to_s).merge(marcas.compact)
  end

  # O que faz duas cotações serem a MESMA garantia, mesmo com preço, prazo ou valor diferentes.
  def identidade
    outra = Autonomia::Agents::Tools::Native::SeguroGarantia::OutraGarantia.comparavel(garantia['outra_garantia'])
    return identidade_do_processo.merge('outra' => outra) if judicial?

    { 'modalidade' => modalidade, 'empresa' => garantia['cnpj_da_empresa'], 'quem_pede' => garantia['documento_de_quem_pede'],
      'numero' => numero_comparavel(garantia['numero_do_documento']), 'recurso' => garantia['recurso'].to_s, 'outra' => outra }
  end

  # A mesma garantia do contrato com o número de antes, quando ela já foi cotada com o da licitação ou do processo e o do contrato saiu;
  # nil sem ele. Nas judiciais, o do processo administrativo ou um provisório, com qualquer `outra_garantia` (#4061). Na licitação não:
  # outro número é outro edital.
  def identidade_anterior
    anterior = texto('numero_anterior')
    return if anterior.nil?
    return identidade_do_processo.merge('numero' => numero_comparavel(anterior)) if judicial?

    identidade.merge('numero' => numero_comparavel(anterior)) if DE_CONTRATO.include?(modalidade)
  end

  def numero_anterior = (texto('numero_anterior') if identidade_anterior)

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
                         'numero_do_documento' => numero_do_documento, 'objeto' => texto('objeto'), 'tribunal' => texto('tribunal'),
                         'outra_garantia' => texto('outra_garantia'), 'cda' => texto('cda'), 'tributo' => texto('tributo'),
                         'auto_de_infracao' => texto('auto_de_infracao') }
                       .merge(valores, datas, escolhas).to_h { |campo, valor| [campo, (valor if da_modalidade.include?(campo))] }
  end

  # O campo de outra modalidade que o modelo mandou a mais não vale: ele mudaria a identidade da garantia, e com ela a trava que
  # impede a segunda apólice.
  def da_modalidade
    @da_modalidade ||= %w[modalidade] + DE_TODAS + (modalidade == 'executante' ? OPCIONAIS_DO_CONTRATO : OPCIONAIS) +
                       DE_CADA.fetch(modalidade, []) + OPCIONAIS_DE.fetch(modalidade, []) + (documento_de_pessoa? ? DA_PESSOA : [])
  end

  def valores
    { 'valor_da_garantia' => dinheiro('valor_da_garantia'), 'valor_do_documento' => dinheiro('valor_do_documento') }
  end

  def datas
    %w[data_do_documento inicio].index_with { |campo| data(campo) }.merge('fim' => fim_com_os_dias)
  end

  # Sem o arquivo, o cliente diz "acaba em 31/12 e mais 90 dias": a soma é do servidor, nunca do modelo. Um tempo a mais que não dá para
  # somar deixa o fim faltando: ignorado, ele faria uma apólice curta.
  def fim_com_os_dias
    fim = data('fim')
    return fim if fim.nil? || @params['dias_depois_do_fim'].blank?

    dias = Integer(@params['dias_depois_do_fim'].to_s, 10, exception: false)
    fim + dias if dias&.between?(0, MAX_DIAS_A_MAIS)
  end

  def escolhas
    { 'tipo_de_contrato' => da_lista('tipo_de_contrato', TIPOS_DE_CONTRATO), 'recurso' => da_lista('recurso', RECURSOS),
      'cobertura_trabalhista' => booleano('cobertura_trabalhista'), 'cobertura_de_multas' => booleano('cobertura_de_multas').presence,
      'exigencia_a_conferir' => booleano('exigencia_a_conferir').presence, 'anos' => anos,
      'acao' => da_lista('acao', Corpo::ACOES.fetch(modalidade, {}).keys), 'acrescimo' => acrescimo }
  end

  def fim_da_vigencia
    inicio = garantia_lida['inicio']
    return inicio.next_year(garantia_lida['anos']) if ANOS_DE.key?(modalidade)
    return garantia_lida['fim'] unless modalidade == 'licitante'

    [garantia_lida['fim'], inicio + DIAS_DA_LICITACAO].max
  end

  # A empresa não pede garantia a ela mesma: o mesmo CNPJ dos dois lados é troca na leitura do documento.
  def mesma_empresa?
    empresa = garantia_lida['cnpj_da_empresa']
    empresa.present? && empresa == garantia_lida['documento_de_quem_pede']
  end

  # O fim do contrato, antes dos dias a mais: somados, eles esconderiam o período ao contrário.
  def periodo_invertido?
    DE_CADA.fetch(modalidade).include?('fim') && garantia_lida['inicio'] && garantia_lida['fim'] && data('fim') <= garantia_lida['inicio']
  end

  def documento_de_quem_pede
    digitos = digitos_de_quem_pede
    return digitos if documento_de_pessoa? && Cpf.valido?(digitos)

    Parametro.cnpj(@params['documento_de_quem_pede'])
  end

  def documento_de_pessoa?
    documento = @params['documento_de_quem_pede'].to_s.upcase.delete('^A-Z0-9')
    COM_PESSOA.include?(modalidade) && documento == digitos_de_quem_pede && documento.length == CPF
  end

  def digitos_de_quem_pede
    @params['documento_de_quem_pede'].to_s.delete('^0-9')
  end

  def cep
    digitos = @params['cep_de_quem_pede'].to_s.delete('^0-9')
    digitos if digitos.length == CEP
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
end
