# O FORMULÁRIO DA PÁGINA "PREÇOS DOS AGENTES" do super admin (#3719, PR 5a). Uma linha por agente cobrado
# (`PlanoDeAgente.agentes`): o preço por mês em reais, os dias grátis e o interruptor da oferta (decisão 17).
#
# - Lê o que está gravado direto do banco, não do cache: a página abre com o Redis fora. JSON quebrado na configuração
#   não derruba a página: ela mostra os padrões e avisa que salvar grava os valores da tela no lugar.
# - Os campos abrem com o valor em vigor. O JSON guarda só o que difere do padrão do código: valor igual ao padrão, ou
#   campo vazio, volta ao padrão. Agentes fora da lista e campos que a página não edita ficam como estavam.
# - A validação é aqui, no servidor, com o erro na própria linha (o texto da tela diz o que fazer). O preço chega como
#   "R$ 1.234,56" (pt_BR: ponto de milhar, vírgula de centavos) e é lido sem expressão regular.
# - Salvar passa SEMPRE pelo `InstallationConfig#save`: o `after_save` da saída do 0 (`PlanosDeAgente::SaidaDoZero`)
#   e a limpeza do cache rodam como em qualquer save. A prévia (`previa`) é a mesma regra, sem gravar.
class Autonomia::PrecosDosAgentes::Formulario
  CONFIG = Autonomia::PrecosDosAgentes::CONFIG
  CAMPOS = %w[preco_mensal_centavos dias_gratis oferta_ligada].freeze

  # `preco` e `dias`: o texto do campo ('' = padrão); `oferta`: o interruptor; `erros`: { campo => motivo }.
  # `vigente`: o que vale hoje (o gravado sobre o padrão); `padrao`: o padrão do código. Os dois são `PrecosDosAgentes::Preco`.
  Linha = Data.define(:agente, :padrao, :vigente, :preco, :dias, :oferta, :erros) do
    # Preço e dias como os do padrão (a oferta aparece no resumo, não no selo).
    def preco_padrao?
      %i[preco_mensal_centavos dias_gratis].all? { |campo| vigente.public_send(campo) == padrao.public_send(campo) }
    end

    def sem_cobranca?
      vigente.preco_mensal_centavos.zero?
    end

    # O campo tem um valor que se lê e que difere do padrão: a página oferece "Voltar ao padrão".
    def fora_do_padrao?(campo)
      lido = campo == :preco ? Autonomia::PrecosDosAgentes::Formulario.centavos(preco) : Autonomia::PrecosDosAgentes::Formulario.dias(dias)
      lido.first && lido.first != (campo == :preco ? padrao.preco_mensal_centavos : padrao.dias_gratis)
    end
  end

  attr_reader :linhas

  # -> [centavos, nil], [nil, nil] (vazio) ou [nil, motivo]. Motivos: :negativo, :formato, :teto.
  def self.centavos(texto)
    limpo = texto.to_s.strip.delete_prefix('R$').strip
    return [nil, nil] if limpo.empty?

    reais, fracao = limpo.split(',', 2).then { |partes| [partes[0].to_s.split('.', -1), partes[1].to_s] }
    motivo = motivo_do_preco(limpo, reais, fracao)
    return [nil, motivo] if motivo

    valor = (reais.join.to_i * 100) + fracao.ljust(2, '0').to_i
    valor > Autonomia::PrecosDosAgentes::TETO_CENTAVOS ? [nil, :teto] : [valor, nil]
  end

  # `reais`: os grupos separados por ponto; `fracao`: o que vem depois da vírgula. -> o motivo da recusa, ou nil.
  def self.motivo_do_preco(limpo, reais, fracao)
    return :negativo if limpo.start_with?('-')

    :formato unless limpo.delete('0-9.,').empty? && limpo.count(',') <= 1 && numero_de_reais?(reais, fracao)
  end

  # "297.50" não é R$ 29.750,00: o ponto só separa milhar, em grupos de três dígitos; os centavos têm até dois.
  def self.numero_de_reais?(reais, fracao)
    reais.drop(1).all? { |grupo| grupo.length == 3 } && fracao.length <= 2 && !(reais.join.empty? && fracao.empty?)
  end

  # -> [dias, nil], [nil, nil] (vazio) ou [nil, motivo]. Motivos: :dias_formato, :dias_faixa.
  def self.dias(texto)
    limpo = texto.to_s.strip
    return [nil, nil] if limpo.empty?

    numero = Integer(limpo, 10, exception: false)
    return [nil, :dias_formato] if numero.nil?

    numero.between?(0, Autonomia::PrecosDosAgentes::TETO_DIAS) ? [numero, nil] : [nil, :dias_faixa]
  end

  # 29_700 -> "297,00"; 123_456_789 -> "1.234.567,89".
  def self.reais(centavos)
    inteiro = ActiveSupport::NumberHelper.number_to_delimited(centavos / 100, delimiter: '.')
    "#{inteiro},#{format('%02d', centavos % 100)}"
  end

  def initialize
    @registro = InstallationConfig.find_by(name: CONFIG)
    @bruto = @registro&.value
    @atual = ler_atual
    @linhas = Autonomia::PlanoDeAgente.agentes.map { |agente| linha_gravada(agente) }
  end

  # A configuração gravada não é um JSON que se leia: hoje valem os padrões.
  def config_quebrada?
    @atual.nil?
  end

  # Recebe o envio da página: { agente => { 'preco' => '297,00', 'dias' => '7', 'oferta' => '1' } }. Agente ausente do
  # envio fica como está gravado. -> true quando todas as linhas valem.
  def receber(envio)
    @linhas = Autonomia::PlanoDeAgente.agentes.map do |agente|
      campos = envio[agente]
      campos ? linha_enviada(agente, campos) : linha_gravada(agente)
    end
    valido?
  end

  def valido?
    linhas.all? { |linha| linha.erros.empty? }
  end

  # O valor que a página grava: JSON em texto (o mesmo formato da página de código do super admin), ou nil quando
  # tudo é o padrão.
  def novo_valor
    novo = (@atual || {}).deep_dup
    linhas.each do |linha|
      entrada = (novo[linha.agente].is_a?(Hash) ? novo[linha.agente] : {}).except(*CAMPOS)
      entrada.merge!(gravavel(linha))
      entrada.empty? ? novo.delete(linha.agente) : novo[linha.agente] = entrada
    end
    novo.empty? ? nil : JSON.pretty_generate(novo)
  end

  # -> { agente => { preco:, planos:, liberados: } } dos agentes cujo preço sai do 0 com este envio.
  def previa
    @previa ||= Autonomia::PlanosDeAgente::SaidaDoZero.previa(antes: @bruto, depois: novo_valor)
  end

  # Identifica o que a prévia mostrou: o que estava gravado, o que vai gravar e quantas contas a saída do 0 alcança.
  # Se qualquer um mudou até o "Salvar e aplicar" (outra pessoa salvou, uma conta contratou ou foi liberada), a
  # prévia aparece de novo em vez de gravar.
  def assinatura
    contagem = previa.transform_values { |saida| saida.slice(:planos, :liberados) }
    Digest::SHA256.hexdigest([@bruto, novo_valor, contagem].to_json)
  end

  # Quantas contas saem do grátis com este envio: uma conta com dois agentes no 0 conta uma vez; as liberadas recebem
  # o preço e seguem sem pagar, então ficam de fora. Contado antes de salvar (depois, os planos já não estão no 0).
  def contas_que_saem_do_gratis
    return 0 if previa.empty?

    Autonomia::PlanoDeAgente.where(agente: previa.keys, preco_mensal_centavos: 0, liberado: false).distinct.count(:account_id)
  end

  def salvar!
    registro = @registro || InstallationConfig.new(name: CONFIG, locked: false)
    registro.value = novo_valor
    registro.save!
  end

  private

  def ler_atual
    Autonomia::PrecosDosAgentes.ler(@bruto)
  rescue JSON::ParserError
    nil
  end

  # O que vale hoje, com o campo cheio do valor em vigor.
  def linha_gravada(agente)
    vigente = vigente_de(agente)
    Linha.new(agente: agente, padrao: Autonomia::PrecosDosAgentes.padrao_de(agente), vigente: vigente,
              preco: self.class.reais(vigente.preco_mensal_centavos), dias: vigente.dias_gratis.to_s,
              oferta: vigente.oferta_ligada, erros: {})
  end

  def linha_enviada(agente, campos)
    preco = campos['preco'].to_s.strip
    dias = campos['dias'].to_s.strip
    erros = { preco: self.class.centavos(preco).last, dias: self.class.dias(dias).last }.compact
    Linha.new(agente: agente, padrao: Autonomia::PrecosDosAgentes.padrao_de(agente), vigente: vigente_de(agente),
              preco: preco, dias: dias, oferta: campos['oferta'] == '1', erros: erros)
  end

  def vigente_de(agente)
    Autonomia::PrecosDosAgentes.de(agente, @atual || {})
  end

  # Só o que difere do padrão do código; igual ao padrão (ou vazio) não vai para o JSON.
  def gravavel(linha)
    centavos = self.class.centavos(linha.preco).first
    dias = self.class.dias(linha.dias).first
    { 'preco_mensal_centavos' => (centavos unless centavos == linha.padrao.preco_mensal_centavos),
      'dias_gratis' => (dias unless dias == linha.padrao.dias_gratis),
      'oferta_ligada' => (linha.oferta unless linha.oferta == linha.padrao.oferta_ligada) }.compact
  end
end
