# A LICITAÇÃO PELO LINK DO PNCP (#3967), o portal oficial das compras públicas (Lei 14.133/2021): os dados que o órgão informou e os
# arquivos dela, sem chave. O endereço é montado aqui, com o CNPJ do órgão, o ano e o número da compra tirados do link: o link do
# cliente nunca é aberto. Mesmas proteções das bases (`Bases::Download`: só HTTPS, só este host, teto de tamanho e prazo) e o teto por
# host das ferramentas prontas (`TetoDoProvedor`).
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Pncp
  Edital = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital
  Prontas = Autonomia::FerramentasProntas
  Falha = Prontas::Bases::Falha

  HOST = 'pncp.gov.br'.freeze
  HOSTS = [HOST, "www.#{HOST}"].freeze
  # Os tipos de documento do PNCP que falam de garantia, na ordem de leitura: edital, minuta do contrato, termo de referência, projeto
  # básico e aviso de contratação direta. Pesquisa de preço, estudo técnico e anexo de itens ficam de fora.
  TIPOS = [2, 3, 4, 6, 1].freeze
  MAX_ARQUIVOS = 4
  ANOS = (2021..2100)
  SEQUENCIAIS = (1..9_999_999)
  MAX_NO_ZIP = 3
  # Segundos: cada pedido, e todos juntos. O que não deu tempo fica de fora, e a leitura segue com o que veio.
  PRAZO = 15
  PRAZO_TOTAL = 30
  ZIP = "PK\x03\x04".b.freeze

  Compra = Struct.new(:cnpj, :ano, :sequencial) do
    def chave
      to_a.join('-')
    end
  end

  # -> a Compra do link da licitação no PNCP, ou do número de controle (CNPJ-1-NÚMERO/ANO); nil quando não é nenhum dos dois.
  def self.compra(texto)
    texto = texto.to_s.strip
    cnpj, ano, sequencial = do_link(texto) || do_controle(texto)
    cnpj = Prontas::Parametro.digitos(cnpj, 14)
    ano = Prontas::Parametro.inteiro(ano, ANOS)
    sequencial = Prontas::Parametro.inteiro(sequencial, SEQUENCIAIS)
    Compra.new(cnpj, ano, sequencial) if cnpj && ano && sequencial
  end

  def self.do_link(texto)
    uri = URI.parse(texto.include?('://') ? texto : "https://#{texto}")
    pedacos = uri.path.to_s.split('/')
    pedacos.drop(pedacos.index('editais') + 1).first(3) if HOSTS.include?(uri.host.to_s.downcase) && pedacos.include?('editais')
  rescue URI::InvalidURIError
    nil
  end

  def self.do_controle(texto)
    cnpj, _tipo, numero = texto.split('-')
    sequencial, ano = numero.to_s.split('/')
    [cnpj, ano, sequencial]
  end

  def initialize(compra, conta:)
    @compra = compra
    @conta = conta
    @download = Prontas::Bases::Download.new(hosts: [HOST])
    @ate_em = PRAZO_TOTAL.seconds.from_now
  end

  # -> o que o órgão informou, com os nomes dos parâmetros da cotação; nil quando a compra não existe.
  def dados
    dado = json("/api/consulta/v1/orgaos/#{@compra.cnpj}/compras/#{@compra.ano}/#{@compra.sequencial}")
    return if dado.nil?

    { 'tipo' => 'edital', 'quem_pede' => texto(dado.dig('orgaoEntidade', 'razaoSocial')), 'documento_de_quem_pede' => @compra.cnpj,
      'numero_do_documento' => numero(dado), 'objeto' => texto(dado['objetoCompra']), 'situacao' => texto(dado['situacaoCompraNome']),
      'valor_do_documento' => valor(dado['valorTotalEstimado']), 'data_do_documento' => texto(dado['dataPublicacaoPncp'], 10),
      'entrega_ate' => texto(dado['dataEncerramentoProposta'], 16)&.tr('T', ' ') }.compact
  end

  # -> os arquivos da licitação que deu para abrir.
  def arquivos
    lista = Array(json("/api/pncp/v1/orgaos/#{@compra.cnpj}/compras/#{@compra.ano}/#{@compra.sequencial}/arquivos"))
    lista = lista.select { |item| item['statusAtivo'] && TIPOS.include?(item['tipoDocumentoId']) }
    lista = lista.sort_by { |item| [TIPOS.index(item['tipoDocumentoId']), item['sequencialDocumento'].to_i] }
    lista.first(MAX_ARQUIVOS).flat_map { |item| abrir(item) }.first(MAX_ARQUIVOS)
  end

  private

  def texto(valor, tamanho = 600)
    valor.to_s.squish.first(tamanho).presence
  end

  def numero(dado)
    [dado['modalidadeNome'], [dado['numeroCompra'], dado['anoCompra']].compact.join('/')].compact_blank.join(' ').presence
  end

  # O PNCP manda 0 quando o valor é sigiloso ou não foi informado.
  def valor(numero)
    numero.to_f.round(2) if numero.is_a?(Numeric) && numero.positive?
  end

  # Um arquivo que falha não derruba os outros.
  def abrir(item)
    caminho = "/pncp-api/v1/orgaos/#{@compra.cnpj}/compras/#{@compra.ano}/#{@compra.sequencial}/arquivos/#{item['sequencialDocumento'].to_i}"
    baixado = baixar(caminho, Edital::Arquivo::MAX_BYTES)
    return [] if baixado.nil?

    zip?(baixado) ? do_zip(baixado) : [Edital::Arquivo.new(baixado.path, item['titulo'])]
  rescue Falha, Edital::Arquivo::Ilegivel, Zip::Error, Zlib::Error => e
    Rails.logger.warn("[autonomia][garantia] arquivo_do_pncp_nao_abriu #{e.class}")
    []
  ensure
    baixado&.close!
  end

  def zip?(arquivo)
    File.binread(arquivo.path, ZIP.bytesize) == ZIP
  end

  def do_zip(arquivo)
    Zip::File.open(arquivo.path) do |zip|
      pdfs = zip.entries.select { |item| item.file? && item.name.b.downcase.end_with?('.pdf') && item.size <= Edital::Arquivo::MAX_BYTES }
      pdfs.first(MAX_NO_ZIP).filter_map { |item| pdf_do_zip(item) }
    end
  end

  # O tamanho anunciado no zip pode mentir: lê até um byte além do teto, e o `Arquivo` recusa o que passou.
  def pdf_do_zip(item)
    Tempfile.create('edital', binmode: true) do |copia|
      copia.write(item.get_input_stream.read(Edital::Arquivo::MAX_BYTES + 1))
      copia.flush
      Edital::Arquivo.new(copia.path, File.basename(item.name.b))
    end
  rescue Edital::Arquivo::Ilegivel
    nil
  end

  def json(caminho)
    baixado = baixar(caminho, Prontas::Bases::Download::MAX_JSON)
    baixado && JSON.parse(baixado.read)
  rescue JSON::ParserError, EncodingError
    raise Falha, 'formato_mudou'
  ensure
    baixado&.close!
  end

  def baixar(caminho, max_bytes)
    teto = Prontas::TetoDoProvedor
    raise Falha, 'limite_da_fonte' if teto.desligado?(HOST) || !teto.reservar!(HOST, conta: @conta.id)

    resta = (@ate_em - Time.current).floor
    raise Falha, 'tempo_esgotado' if resta < 1

    @download.baixar("https://#{HOST}#{caminho}", max_bytes: max_bytes, prazo: [PRAZO, resta].min, nao_encontrado: :nil)
  end
end
