# O que o PDF guardado num seguro diz de diferente do cadastro (#4066), para a corretora resolver com um toque
# (Carteira::Pdf::Conferencia). Fica em `coberturas['diferente']`: o caso, o número, as datas e o nome do segurado que estão no
# PDF. O CPF ou o CNPJ lido serve só para comparar: dele fica guardado apenas se é outro (`outro_documento`) ou o mesmo
# (`mesmo_documento`). Faltando um dos dois, não se sabe, e não há marca. `mesmo_carro` quem põe é Carteira::Coberturas::Ler.
#
# O caso é o primeiro que servir:
# - `nao_e_apolice`: o leitor disse que o arquivo não é uma apólice. Vem antes de tudo: a proposta de renovação não renova nada;
# - `numero`: a seguradora, o número e o fim já são de outro seguro da conta;
# - `outro`: o segurado é outro. Com CPF ou CNPJ nos dois lados, decide o documento; faltando um, o nome, sem contar acento,
#   maiúscula nem espaço, e só quando o número ou uma data também é diferente: o nome abreviado, sozinho, não é outra pessoa.
#   Sem nada para comparar, não é outro;
# - `renovacao`: começa perto do fim do cadastro (Carteira::Renovacao::Ligar::TOLERANCIA) e termina depois dele. Leva também o
#   que a apólice nova precisa, para não ler de novo;
# - `igual`: o PDF é deste seguro, com o número ou as datas diferentes.
class Carteira::Coberturas::Diferenca
  NAO_E_APOLICE = Carteira::Leitor::Resultado::NAO_E_APOLICE
  NUMERO = 'numero'.freeze
  OUTRO = 'outro'.freeze
  RENOVACAO = 'renovacao'.freeze
  IGUAL = 'igual'.freeze
  COMPARADOS = %w[numero inicio_vigencia fim_vigencia].freeze
  DA_APOLICE_NOVA = %w[tipo seguradora valor_centavos bem].freeze
  LIDOS = (COMPARADOS + DA_APOLICE_NOVA + %w[segurado_nome segurado_documento]).freeze

  # resultado: o Carteira::Leitor::Resultado do PDF. -> o aviso, ou nil quando ele não foi lido ou não diz nada diferente.
  def self.do_resultado(apolice, resultado)
    return { 'caso' => NAO_E_APOLICE } if resultado.recusa == NAO_E_APOLICE

    new(apolice, resultado.campos).call if resultado.lido?
  end

  # item: o Carteira::LeituraItem do anexar. Só o que foi lido com certeza.
  def self.do_item(apolice, item)
    lido = Carteira::ItemLido.new(item)
    new(apolice, LIDOS.index_with { |nome| lido.certo(nome) })
  end

  # Só o número ou as datas são outros, e o CPF ou o CNPJ está nos dois lados e é o mesmo.
  def self.da_mesma_pessoa?(aviso)
    [IGUAL, RENOVACAO].include?(aviso.to_h['caso']) && aviso['mesmo_documento'] == true
  end

  # A corretora disse que o PDF é deste seguro. -> o que sobra do aviso, sem olhar o segurado, ou nil.
  def self.sem_o_segurado(apolice, aviso)
    new(apolice, aviso, olhar_segurado: false).call&.merge(aviso.slice('segurado', 'outro_documento'))
  end

  # Os COMPARADOS que o PDF traz diferentes. Só conta letra e número: ponto, traço e espaço não são diferença.
  def self.diferentes(apolice, lidos)
    COMPARADOS.select do |nome|
      lidos[nome].present? && Carteira::Chave.numero(lidos[nome]) != Carteira::Chave.numero(Carteira::Campos.guardado(apolice[nome]))
    end
  end

  # O aviso como a tela lê: `mudancas` tem a forma das do anexar (Carteira::Pdf::OQueMudou). `soODocumento`: o segurado é outro só
  # pelo CPF ou CNPJ, e os nomes não mostram a diferença. O número dele não está no aviso, nem vai para a tela.
  def self.na_tela(apolice, aviso)
    outro = aviso['caso'] == OUTRO
    mudancas = outro ? os_nomes(apolice, aviso) : os_campos(apolice, aviso)
    { caso: aviso['caso'], segurado: aviso['segurado'], soODocumento: outro && mudancas.empty? && aviso.key?('outro_documento'),
      mudancas: mudancas }
  end

  def self.os_nomes(apolice, aviso)
    nomes = { campo: 'segurado', antes: (apolice.company || apolice.contact).name, noPdf: aviso['segurado'] }
    nomes_diferentes?(nomes[:antes], nomes[:noPdf]) ? [nomes] : []
  end

  def self.os_campos(apolice, aviso)
    diferentes(apolice, aviso).map do |nome|
      { campo: Carteira::ItemLido::DA_TELA.key(nome), antes: Carteira::Campos.guardado(apolice[nome]), noPdf: aviso[nome] }
    end
  end

  def self.nomes_diferentes?(*nomes)
    chaves = nomes.map { |nome| Carteira::Chave.seguradora(nome) }
    chaves.none?(&:empty?) && chaves.uniq.many?
  end
  private_class_method :os_nomes, :os_campos

  # lidos: { nome do leitor => valor na forma do banco }.
  def initialize(apolice, lidos, olhar_segurado: true)
    @apolice = apolice
    @lidos = lidos
    @olhar_segurado = olhar_segurado
  end

  def call
    caso = qual_caso
    return if caso.nil?

    { 'caso' => caso, **@lidos.slice(*COMPARADOS), 'segurado' => @lidos['segurado_nome'], **da_apolice_nova,
      'outro_documento' => (true if outro_documento?), 'mesmo_documento' => (true if mesmo_documento?) }.compact
  end

  # A vigência do PDF continua a do cadastro.
  def emenda?
    comeca, termina = @lidos.values_at('inicio_vigencia', 'fim_vigencia').map { |data| data && Date.iso8601(data) }
    fim = @apolice.fim_vigencia
    comeca.present? && termina.present? && termina > fim && (comeca - fim).abs <= Carteira::Renovacao::Ligar::TOLERANCIA
  end

  # O PDF traz com o que ser comparado.
  def comparavel?
    @lidos.values_at('numero', 'fim_vigencia').any?(&:present?)
  end

  private

  def qual_caso
    return NUMERO if numero_de_outro_seguro?
    return OUTRO if @olhar_segurado && outro_segurado?
    return RENOVACAO if emenda?

    IGUAL if diferentes?
  end

  def da_apolice_nova
    emenda? ? @lidos.slice(*DA_APOLICE_NOVA) : {}
  end

  # A seguradora do PDF pode estar escrita de outro jeito no cadastro: vale também a deste seguro.
  def numero_de_outro_seguro?
    numero = Carteira::Chave.numero(@lidos['numero'])
    return false if numero.empty?

    seguradoras = [Carteira::Chave.seguradora(@lidos['seguradora']), @apolice.seguradora_chave]
    Carteira::Apolice.where(account_id: @apolice.account_id, seguradora_chave: seguradoras, numero_chave: numero).where.not(id: @apolice.id)
                     .exists?(fim_vigencia: @lidos['fim_vigencia'] || @apolice.fim_vigencia)
  end

  def outro_segurado?
    return outro_documento? if documentos.all?

    diferentes? && self.class.nomes_diferentes?(segurado.name, @lidos['segurado_nome'])
  end

  def diferentes? = self.class.diferentes(@apolice, @lidos).any?

  def outro_documento?
    documentos.all? && documentos.uniq.many?
  end

  def mesmo_documento?
    documentos.all? && documentos.uniq.one?
  end

  # [o do seguro, o do PDF], na forma de comparação; nil no que falta.
  def documentos
    @documentos ||= [@apolice.dono_documento || Relacionamentos::Documentos.new(@apolice.account).ler(segurado)&.valor,
                     Carteira::DonoDoSeguro.canonico(@lidos['segurado_documento'])]
  end

  def segurado = @apolice.company || @apolice.contact
end
