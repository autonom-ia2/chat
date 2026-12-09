# #1431 (F1, PR 2a #3536) — os blocos da apresentação para o corte por seção: 1 slide = 1 seção.
# - título da seção: o texto do espaço reservado de título do slide (`title` / `ctrTitle`); sem ele, "Slide N";
# - cada caixa de texto vira um parágrafo com um item por parágrafo dela (o marcador do slide);
# - tabela: a primeira linha é o cabeçalho só quando a tabela a marca como tal (`a:tblPr firstRow`, o "Linha de
#   cabeçalho" do PowerPoint); sem a marca, as fileiras sem rótulo, como no PDF;
# - as notas do apresentador entram no fim da seção do slide;
# - número, data e rodapé do slide ficam fora;
# - a ordem é a da apresentação (`ppt/presentation.xml`, pela lista de slides e as relações), e o número do slide nessa
#   ordem vai como página de cada bloco. Sem essa lista, a ordem do número do arquivo, como no texto;
# - o que se lê além dos slides (a apresentação, as relações e as notas) divide um teto só com eles, MAX_DECOMPRESSED_BYTES.
module Autonomia::Agents::Knowledge::Processors::PptxBlocos
  include Autonomia::Agents::Knowledge::Processors::Blocos

  NS_BLOCOS = { 'a' => 'http://schemas.openxmlformats.org/drawingml/2006/main',
                'p' => 'http://schemas.openxmlformats.org/presentationml/2006/main',
                'r' => 'http://schemas.openxmlformats.org/officeDocument/2006/relationships' }.freeze
  APRESENTACAO = 'ppt/presentation.xml'.freeze
  RELACOES_DA_APRESENTACAO = 'ppt/_rels/presentation.xml.rels'.freeze
  RESERVADOS_DE_TITULO = %w[title ctrTitle].freeze
  RESERVADOS_FORA = %w[sldNum dt ftr hdr sldImg].freeze
  RELACAO_DAS_NOTAS = '/notesSlide'.freeze
  ROTULO_DO_SLIDE = 'Slide'.freeze

  private

  def blocos_da_apresentacao(zip, slides)
    @lido_alem_dos_slides = slides.sum(&:size)
    ordem_da_apresentacao(zip, slides).each_with_index.flat_map { |entrada, indice| blocos_do_slide(zip, entrada, indice + 1) }
  end

  def ordem_da_apresentacao(zip, slides)
    alvos = relacoes(zip.find_entry(RELACOES_DA_APRESENTACAO))
    lista = ler_parte(zip.find_entry(APRESENTACAO))&.xpath('//p:sldIdLst/p:sldId/@r:id', NS_BLOCOS)
    nomes = lista.to_a.filter_map { |id| alvos[id.value]&.then { |alvo| caminho_no_zip('ppt', alvo) } }
    ordenados = nomes.filter_map { |nome| slides.find { |entrada| entrada.name == nome } }
    ordenados.any? ? ordenados : slides
  end

  def blocos_do_slide(zip, entrada, numero)
    titulo, corpo = titulo_e_corpo(ler_xml(entrada), numero)
    corpo += caixas_das_notas(zip, entrada, numero)
    return [] if titulo.nil? && corpo.empty?

    [bloco_de_titulo(1, titulo || "#{ROTULO_DO_SLIDE} #{numero}", pagina: numero), *corpo]
  end

  # [título do slide, blocos do corpo]: o primeiro espaço reservado de título com texto é o título; o resto, corpo.
  def titulo_e_corpo(doc, numero)
    titulo = nil
    corpo = formas(doc&.at_xpath('//p:cSld/p:spTree', NS_BLOCOS)).filter_map do |forma|
      next tabela_do_slide(forma, numero) if forma.name == 'graphicFrame'

      paragrafos = paragrafos_da_forma(forma)
      next if paragrafos.empty?
      next bloco_de_lista(paragrafos, pagina: numero) unless titulo.nil? && de_titulo?(forma)

      titulo = paragrafos.join(' ')
      nil
    end
    [titulo, corpo]
  end

  def de_titulo?(forma)
    RESERVADOS_DE_TITULO.include?(reservado(forma))
  end

  def reservado(forma)
    forma.at_xpath('./p:nvSpPr/p:nvPr/p:ph/@type', NS_BLOCOS)&.value
  end

  # As formas na ordem da árvore do slide; o grupo de formas só as embrulha.
  def formas(arvore)
    return [] if arvore.nil?

    arvore.element_children.flat_map do |forma|
      next formas(forma) if forma.name == 'grpSp'

      %w[sp graphicFrame].include?(forma.name) ? [forma] : []
    end
  end

  # Número do slide, data, rodapé e cabeçalho não são conteúdo.
  def paragrafos_da_forma(forma)
    return [] if RESERVADOS_FORA.include?(reservado(forma))

    forma.xpath('./p:txBody/a:p', NS_BLOCOS).map { |paragrafo| paragrafo.xpath('.//a:t', NS_BLOCOS).map(&:text).join.strip }
         .compact_blank
  end

  def tabela_do_slide(forma, numero)
    fileiras = forma.xpath('.//a:tbl/a:tr', NS_BLOCOS).map do |fileira|
      fileira.xpath('./a:tc', NS_BLOCOS).map { |celula| celula.xpath('.//a:t', NS_BLOCOS).map(&:text).join(' ').strip }
    end
    return if fileiras.size < 2

    de_cabecalho = cabecalho_marcado?(forma) ? 1 : 0
    bloco_de_tabela(fileiras.first(de_cabecalho).first.to_a, fileiras.drop(de_cabecalho), pagina: numero)
  end

  def cabecalho_marcado?(forma)
    %w[1 true].include?(forma.at_xpath('.//a:tbl/a:tblPr/@firstRow', NS_BLOCOS)&.value)
  end

  # As notas do apresentador do slide (o espaço reservado do corpo da página de notas).
  def caixas_das_notas(zip, entrada, numero)
    nome = relacoes(zip.find_entry(relacoes_do(entrada.name)), tipo: RELACAO_DAS_NOTAS).values.first
    doc = nome && ler_parte(zip.find_entry(caminho_no_zip(File.dirname(entrada.name), nome)))
    return [] if doc.nil?

    formas(doc.at_xpath('//p:cSld/p:spTree', NS_BLOCOS)).filter_map do |forma|
      next unless reservado(forma) == 'body'

      paragrafos = paragrafos_da_forma(forma)
      bloco_de_lista(paragrafos, pagina: numero) if paragrafos.any?
    end
  end

  # { Id => alvo } das relações de uma parte; com `tipo`, só as relações desse tipo.
  def relacoes(entrada, tipo: nil)
    doc = ler_parte(entrada)
    return {} if doc.nil?

    doc.remove_namespaces!
    doc.xpath('//Relationship').select { |relacao| tipo.nil? || relacao['Type'].to_s.end_with?(tipo) }
       .to_h { |relacao| [relacao['Id'], relacao['Target']] }
  end

  def relacoes_do(nome)
    File.join(File.dirname(nome), '_rels', "#{File.basename(nome)}.rels")
  end

  # O alvo da relação é relativo à pasta da parte que aponta ("../notesSlides/notesSlide1.xml"); o absoluto começa em "/".
  def caminho_no_zip(pasta, alvo)
    Pathname.new("/#{pasta}").join(alvo).cleanpath.to_s.delete_prefix('/')
  end

  # A parte que não é slide, enquanto cabe no teto que divide com os slides; passou dele, fica de fora.
  def ler_parte(entrada)
    return if entrada.nil? || @lido_alem_dos_slides + entrada.size > self.class::MAX_DECOMPRESSED_BYTES

    @lido_alem_dos_slides += entrada.size
    ler_xml(entrada)
  end

  def ler_xml(entrada)
    return if entrada.nil? || entrada.size > self.class::MAX_DECOMPRESSED_BYTES

    Nokogiri::XML(entrada.get_input_stream.read(self.class::MAX_DECOMPRESSED_BYTES).to_s.force_encoding('UTF-8'))
  end
end
