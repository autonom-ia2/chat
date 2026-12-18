# UM WORD DO EDITAL, DO CONTRATO OU DA DECISÃO (#3991), com a mesma cara do `Edital::Arquivo` do PDF, para a `Edital::Leitura`. O texto
# sai pelo leitor de Word da base de conhecimento (`Knowledge::Processors::Docx`: em fluxo, com os tetos dele contra o arquivo-bomba),
# no nosso servidor, sem IA. O Word não tem página no arquivo (quem pagina é o programa que abre): o texto vai em partes de
# PAGINA caracteres, cortadas entre parágrafos, que servem só para achar a frase citada (`NoTexto`); a página não vai ao cliente
# (`sem_paginas?`). Escaneado não existe aqui: o Word sem texto não se lê.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::ArquivoDoWord
  Arquivo = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo
  Processors = Autonomia::Agents::Knowledge::Processors

  TIPO = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'.freeze
  # ~ uma página impressa.
  PAGINA = 3_000
  FONTE = Struct.new(:file, :reference, :source_type)
  # O leitor que parou no teto dele: o Word é grande demais, não quebrado.
  GRANDE_DEMAIS = 'docx_too_large'.freeze

  attr_reader :nome, :paginas

  # O blob do anexo é um Word (.docx)? Pelo tipo ou, quando ele chega genérico, pelo nome. O conteúdo é conferido ao abrir.
  def self.do_tipo?(blob)
    blob.content_type.to_s.downcase.split(';').first == TIPO || blob.filename.to_s.downcase.end_with?('.docx')
  end

  # `file`: o anexo do ActiveStorage (`attachment.file`).
  def initialize(file, nome)
    @nome = nome.to_s.dup.force_encoding('UTF-8').scrub('').squish.first(120)
    raise Arquivo::Ilegivel, 'grande_demais' if file.blob.byte_size > Arquivo::MAX_BYTES

    texto = ler(file)
    raise Arquivo::Ilegivel, 'sem_texto' if texto.length < Arquivo::MINIMO_DE_TEXTO

    @paginas = em_partes(texto).first(Arquivo::MAX_PAGINAS)
  end

  def escaneado? = false

  def data_url = nil

  def sem_paginas? = true

  def incompleto?
    @incompleto || paginas.size >= Arquivo::MAX_PAGINAS
  end

  def inspect
    "#<#{self.class.name} paginas=#{paginas&.size}>"
  end

  private

  def ler(file)
    leitor = Processors::Docx.new(FONTE.new(file, nome, 'docx'))
    texto = leitor.extract.to_s.dup.force_encoding('UTF-8').scrub('').unicode_normalize(:nfc)
    # O XML quebrou no meio: o que veio é só o começo do Word.
    @incompleto = true if leitor.parcial?
    texto.lines.map(&:squish).reject(&:empty?).join("\n")
  rescue Processors::Base::ExtractionError => e
    raise Arquivo::Ilegivel, (e.message == GRANDE_DEMAIS ? 'grande_demais' : 'nao_abriu')
  rescue Processors::Base::UnsupportedFormat, Nokogiri::XML::SyntaxError
    raise Arquivo::Ilegivel, 'nao_abriu'
  end

  # Parágrafos juntos até PAGINA; o parágrafo maior que isso vai sozinho, até o teto da página do PDF (`Arquivo::MAX_DA_PAGINA`).
  def em_partes(texto)
    partes = texto.lines.each_with_object([+'']) do |linha, juntas|
      juntas << +'' if juntas.last.present? && juntas.last.length + linha.length > PAGINA
      juntas.last << linha
    end
    partes.map(&:strip).reject(&:empty?).map { |parte| cortar(parte) }
  end

  def cortar(parte)
    @incompleto = true if parte.length > Arquivo::MAX_DA_PAGINA
    parte.first(Arquivo::MAX_DA_PAGINA)
  end
end
