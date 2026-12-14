# pptx (#3198): um .pptx é um zip com um XML por slide (ppt/slides/slideN.xml). Lê os slides na ordem do
# número, junta os nós de texto `a:t` de cada parágrafo `a:p` e marca o começo de cada slide. Como o docx: no
# nosso servidor, sem IA, com teto do XML descomprimido (anti zip-bomb).
class Autonomia::Agents::Knowledge::Processors::Pptx < Autonomia::Agents::Knowledge::Processors::Base
  include Autonomia::Agents::Knowledge::Processors::PptxBlocos

  PREFIXO = 'ppt/slides/slide'.freeze
  SUFIXO = '.xml'.freeze
  NS = { 'a' => 'http://schemas.openxmlformats.org/drawingml/2006/main' }.freeze
  MAX_DECOMPRESSED_BYTES = 50_000_000
  # #3540 — cada slide vira árvore na memória sozinho (~20 bytes por byte de XML): o slide maior que isto para a leitura
  # ali. As notas e a apresentação também passam por este teto (PptxBlocos#ler_xml).
  MAX_DO_SLIDE = 4_000_000
  TEXTOS = [Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_CDATA].freeze
  # O "Slide N:" e a linha em branco entre um slide e outro, além do XML, no máximo previsto para o texto do slide.
  MARGEM_DO_SLIDE = 20

  def extract
    ensure_gem!
    begin
      slides_text
    rescue Zip::Error => e
      raise ExtractionError, "pptx_parse_failed: #{e.message}"
    end
  end

  private

  def slides_text
    with_tempfile do |path|
      Zip::File.open(path) do |zip|
        slides = slide_entries(zip)
        raise ExtractionError, 'pptx_missing_slides' if slides.empty?

        textos_dos_slides(zip, slides_que_cabem(slides)).join("\n\n")
      end
    end
  end

  # #3540 — os slides na ordem do número, até o primeiro que passa de um teto: o XML dele (MAX_DO_SLIDE), o XML somado
  # (MAX_DECOMPRESSED_BYTES, anti zip-bomb) ou o texto somado (MAX_CARACTERES, contado em fluxo, sem montar a árvore). Com
  # a flag (Base#estrutura_ligada?), os de depois ficam de fora e vão ao aviso ("Li 80 dos 200 slides"). Sem a flag (o anexo
  # da conversa, a Lia, o Guia), ou se nem o primeiro slide cabe, grande demais, como antes.
  def slides_que_cabem(slides)
    xml = 0
    caracteres = 0
    lidos = slides.take_while do |entry|
      entry.size <= MAX_DO_SLIDE && (xml += entry.size) <= MAX_DECOMPRESSED_BYTES &&
        (caracteres += caracteres_do(entry)) <= MAX_CARACTERES
    end
    return slides if lidos.size == slides.size
    raise ExtractionError, 'pptx_too_large' if lidos.empty? || !estrutura_ligada?

    registrar_parte_lida('slides', lidas: lidos.size, total: slides.size)
    lidos
  end

  # Os caracteres dos nós de texto do slide, em fluxo. O XML quebrado conta o que leu até ali (a árvore de depois, em modo de
  # recuperação, também não passa disso).
  def caracteres_do(entry)
    total = 0
    Nokogiri::XML::Reader(entry.get_input_stream).each { |no| total += no.value.to_s.length if TEXTOS.include?(no.node_type) }
    total
  rescue Nokogiri::XML::SyntaxError
    total
  end

  # #1431 (PR 2a) — com a flag, os blocos slide a slide (PptxBlocos); o texto é o de antes. #3536: cada slide é lido uma
  # vez, e o texto dele sai do mesmo XML dos blocos e soma no orçamento deles; o slide que os blocos não leram (a flag
  # desligada, o slide fora da lista da apresentação, o orçamento estourado) é lido aqui. O texto segue a ordem do arquivo.
  # O orçamento nasce do máximo que o texto da apresentação inteira pode ter (o XML de cada slide), não do que já foi lido:
  # as notas do primeiro slide não estouram antes de os outros contarem.
  def textos_dos_slides(zip, slides)
    numeros = slides.each_with_index.to_h { |entry, index| [entry.name, index + 1] }
    textos = {}
    a_ler = slides.sum { |entry| entry.size + MARGEM_DO_SLIDE }
    entregar_blocos(referencia: '', a_ler: a_ler) { blocos_da_apresentacao(zip, slides, ao_ler: guardar_texto(textos, numeros)) }
    slides.filter_map { |entry| textos.fetch(entry.name) { slide_text(ler_xml(entry), numeros[entry.name]) } }
  end

  # O texto de cada slide que os blocos leem, trocando a previsão do orçamento pelo lido.
  def guardar_texto(textos, numeros)
    lambda do |entry, doc|
      textos[entry.name] = slide_text(doc, numeros[entry.name])
      lido_para_o_orcamento(textos[entry.name], entry.size + MARGEM_DO_SLIDE)
    end
  end

  # Os slides pelo número do nome (slide2 antes de slide10), não pela ordem do zip. `ppt/slides/_rels/...` e
  # outros arquivos da pasta ficam de fora: o meio do nome tem que ser só o número. Limitação conhecida: a ordem
  # oficial mora em ppt/presentation.xml; o PowerPoint renumera os arquivos ao salvar, mas um arquivo montado por
  # outra ferramenta pode sair fora de ordem. Slide oculto também entra.
  def slide_entries(zip)
    zip.entries.filter_map { |entry| numero_do_slide(entry.name)&.then { |numero| [numero, entry] } }
       .sort_by(&:first).map(&:last)
  end

  def numero_do_slide(nome)
    return unless nome.start_with?(PREFIXO) && nome.end_with?(SUFIXO)

    Integer(nome.delete_prefix(PREFIXO).delete_suffix(SUFIXO), 10, exception: false)
  end

  def slide_text(doc, numero)
    return if doc.nil?

    paragrafos = doc.xpath('//a:p', NS).map { |para| para.xpath('.//a:t', NS).map(&:text).join.strip }.reject(&:empty?)
    "Slide #{numero}:\n#{paragrafos.join("\n")}" if paragrafos.any?
  end

  def ensure_gem!
    require 'zip'
  rescue LoadError
    raise UnsupportedFormat, 'pptx_support_unavailable'
  end
end
