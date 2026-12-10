# Medida por formato (09/12/2026) — grava o conteudo.yml em cada formato de material (o CSV desde o 2b, #3536), com a estrutura que cada programa
# de verdade grava: título e subtítulo, lista e tabela com linha de cabeçalho. TXT e PDF são o controle.
#   bundle exec ruby script/rag_placar/formatos/gerar.rb <pasta de saída>
# Usa só gems do bundle (prawn, prawn-table, caxlsx, rubyzip). Sem rede, sem IA.
# Gerador de fixture da régua, fora do produto: as partes XML dos pacotes Office ficam inteiras, numa linha cada.
# rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Layout/LineLength
require 'bundler/setup'
require 'yaml'
require 'json'
require 'cgi'
require 'csv'
require 'fileutils'
require 'zip'
require 'prawn'
require 'prawn/table'
require 'caxlsx'

CONTEUDO = YAML.safe_load_file(File.join(__dir__, 'conteudo.yml'))
SAIDA = ARGV.fetch(0)
FileUtils.mkdir_p(SAIDA)

def secoes = CONTEUDO.fetch('secoes')
def esc(texto) = CGI.escapeHTML(texto.to_s)

def zipar(caminho, partes)
  FileUtils.rm_f(caminho)
  Zip::File.open(caminho, create: true) do |zip|
    partes.each { |nome, conteudo| zip.get_output_stream(nome) { |io| io.write(conteudo) } }
  end
end

# ---- TXT (controle): o que sai de "salvar como texto" ----
def txt
  linhas = [CONTEUDO['titulo'], '']
  secoes.each do |secao|
    linhas << secao['titulo'].upcase << ''
    secao['blocos'].each do |bloco|
      if bloco['paragrafo']
        linhas << bloco['paragrafo']
      elsif bloco['lista']
        linhas.concat(bloco['lista'].map { |item| "- #{item}" })
      else
        linhas.concat([bloco['tabela']['cabecalho'], *bloco['tabela']['linhas']].map { |linha| linha.join(' | ') })
      end
      linhas << ''
    end
  end
  File.write(File.join(SAIDA, 'formatos.txt'), linhas.join("\n"))
end

# ---- MD ----
def md
  linhas = ["# #{CONTEUDO['titulo']}", '']
  secoes.each do |secao|
    linhas << "## #{secao['titulo']}" << ''
    secao['blocos'].each do |bloco|
      if bloco['paragrafo']
        linhas << bloco['paragrafo']
      elsif bloco['lista']
        linhas.concat(bloco['lista'].map { |item| "- #{item}" })
      else
        cab = bloco['tabela']['cabecalho']
        linhas << "| #{cab.join(' | ')} |" << "|#{cab.map { '---' }.join('|')}|"
        linhas.concat(bloco['tabela']['linhas'].map { |linha| "| #{linha.join(' | ')} |" })
      end
      linhas << ''
    end
  end
  File.write(File.join(SAIDA, 'formatos.md'), linhas.join("\n"))
end

# ---- JSON: o catálogo do produto como um sistema exportaria ----
# Os títulos do conteudo.yml só têm letras, números e espaço.
def chave(texto) = texto.downcase.tr('áàâãéêíóôõúç', 'aaaaeeiooouc').tr(' ', '_')

def json
  doc = { 'produto' => CONTEUDO['titulo'] }
  secoes.each do |secao|
    doc[chave(secao['titulo'])] = secao['blocos'].map do |bloco|
      if bloco['paragrafo']
        bloco['paragrafo']
      elsif bloco['lista']
        bloco['lista']
      else
        cab = bloco['tabela']['cabecalho'].map { |titulo| chave(titulo) }
        bloco['tabela']['linhas'].map { |linha| cab.zip(linha).to_h }
      end
    end
  end
  File.write(File.join(SAIDA, 'formatos.json'), JSON.pretty_generate(doc))
end

# ---- DOCX: Título, Título 1, lista numerada e tabela com linha de cabeçalho que se repete ----
W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' \
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'.freeze

def w_p(texto, estilo: nil, lista: false, negrito: false)
  ppr = +''
  ppr << %(<w:pStyle w:val="#{estilo}"/>) if estilo
  ppr << '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>' if lista
  rpr = negrito ? '<w:rPr><w:b/></w:rPr>' : ''
  %(<w:p>#{"<w:pPr>#{ppr}</w:pPr>" unless ppr.empty?}<w:r>#{rpr}<w:t xml:space="preserve">#{esc(texto)}</w:t></w:r></w:p>)
end

def w_tbl(tabela)
  linhas = [tabela['cabecalho'], *tabela['linhas']].each_with_index.map do |linha, indice|
    trpr = indice.zero? ? '<w:trPr><w:tblHeader/></w:trPr>' : ''
    "<w:tr>#{trpr}#{linha.map { |celula| "<w:tc>#{w_p(celula, negrito: indice.zero?)}</w:tc>" }.join}</w:tr>"
  end
  %(<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="0" w:type="auto"/></w:tblPr>#{linhas.join}</w:tbl>)
end

def docx
  corpo = [w_p(CONTEUDO['titulo'], estilo: 'Title')]
  secoes.each do |secao|
    corpo << w_p(secao['titulo'], estilo: 'Heading1')
    secao['blocos'].each do |bloco|
      if bloco['paragrafo']
        corpo << w_p(bloco['paragrafo'])
      elsif bloco['lista']
        corpo.concat(bloco['lista'].map { |item| w_p(item, estilo: 'ListParagraph', lista: true) })
      else
        corpo << w_tbl(bloco['tabela'])
      end
    end
  end
  estilo = lambda do |id, nome, nivel|
    nivel_xml = nivel ? %(<w:pPr><w:outlineLvl w:val="#{nivel}"/></w:pPr>) : ''
    %(<w:style w:type="paragraph" w:styleId="#{id}"><w:name w:val="#{nome}"/>#{nivel_xml}</w:style>)
  end
  estilos = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles #{W}>) +
            estilo.call('Normal', 'Normal', nil) + estilo.call('Title', 'Title', 0) + estilo.call('Heading1', 'heading 1', 0) +
            estilo.call('ListParagraph', 'List Paragraph', nil) +
            '<w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/></w:style></w:styles>'
  numeracao = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:numbering #{W}><w:abstractNum w:abstractNumId="0">) +
              '<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/></w:lvl></w:abstractNum>' \
              '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>'
  zipar(File.join(SAIDA, 'formatos.docx'), {
          '[Content_Types].xml' => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' \
                                   '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' \
                                   '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' \
                                   '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' \
                                   '<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>',
          '_rels/.rels' => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' \
                           '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
          'word/_rels/document.xml.rels' => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' \
                                            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' \
                                            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>',
          'word/document.xml' => %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document #{W}><w:body>#{corpo.join}</w:body></w:document>),
          'word/styles.xml' => estilos,
          'word/numbering.xml' => numeracao
        })
end

# ---- PPTX: 1 slide por seção, título no espaço de título, texto numa caixa, tabela com "Linha de cabeçalho" ----
P_NS = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' \
       'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ' \
       'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"'.freeze

def a_p(texto) = %(<a:p><a:r><a:rPr lang="pt-BR"/><a:t>#{esc(texto)}</a:t></a:r></a:p>)

def p_caixa(id, nome, paragrafos, titulo: false)
  ph = titulo ? '<p:nvPr><p:ph type="title"/></p:nvPr>' : '<p:nvPr/>'
  %(<p:sp><p:nvSpPr><p:cNvPr id="#{id}" name="#{nome}"/><p:cNvSpPr/>#{ph}</p:nvSpPr><p:spPr/>) +
    %(<p:txBody><a:bodyPr/><a:lstStyle/>#{paragrafos.map { |texto| a_p(texto) }.join}</p:txBody></p:sp>)
end

def p_tabela(id, tabela)
  linhas = [tabela['cabecalho'], *tabela['linhas']].map do |linha|
    %(<a:tr h="370840">#{linha.map { |celula| "<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>#{a_p(celula)}</a:txBody><a:tcPr/></a:tc>" }.join}</a:tr>)
  end
  grade = tabela['cabecalho'].map { '<a:gridCol w="1500000"/>' }.join
  %(<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="#{id}" name="Tabela #{id}"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>) +
    '<p:xfrm><a:off x="0" y="0"/><a:ext cx="9000000" cy="2000000"/></p:xfrm><a:graphic>' \
    '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">' +
    %(<a:tbl><a:tblPr firstRow="1" bandRow="1"/><a:tblGrid>#{grade}</a:tblGrid>#{linhas.join}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>)
end

def pptx
  slides = [[CONTEUDO['titulo'], [p_caixa(3, 'Subtítulo', ['Guia do produto para corretores e clientes'])]]]
  secoes.each do |secao|
    formas = []
    texto = []
    secao['blocos'].each do |bloco|
      if bloco['tabela']
        formas << p_caixa(formas.size + 3, "Texto #{formas.size}", texto) if texto.any?
        texto = []
        formas << p_tabela(formas.size + 3, bloco['tabela'])
      else
        texto.concat(Array(bloco['paragrafo'] || bloco['lista']))
      end
    end
    formas << p_caixa(formas.size + 3, "Texto #{formas.size}", texto) if texto.any?
    slides << [secao['titulo'], formas]
  end
  partes = {}
  slides.each_with_index do |(titulo, formas), indice|
    arvore = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>' +
             p_caixa(2, 'Título', [titulo], titulo: true) + formas.join
    partes["ppt/slides/slide#{indice + 1}.xml"] =
      %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sld #{P_NS}><p:cSld><p:spTree>#{arvore}</p:spTree></p:cSld></p:sld>)
  end
  ids = slides.each_index.map { |indice| %(<p:sldId id="#{256 + indice}" r:id="rId#{indice + 1}"/>) }.join
  rels = slides.each_index.map do |indice|
    %(<Relationship Id="rId#{indice + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide#{indice + 1}.xml"/>)
  end.join
  overrides = slides.each_index.map do |indice|
    %(<Override PartName="/ppt/slides/slide#{indice + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>)
  end.join
  partes['ppt/presentation.xml'] = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:presentation #{P_NS}><p:sldIdLst>#{ids}</p:sldIdLst></p:presentation>)
  partes['ppt/_rels/presentation.xml.rels'] = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">#{rels}</Relationships>)
  partes['_rels/.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' \
                          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/></Relationships>'
  partes['[Content_Types].xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' \
                                  '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' \
                                  '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>' \
                                  "#{overrides}</Types>"
  zipar(File.join(SAIDA, 'formatos.pptx'), partes)
end

# ---- XLSX: uma aba por seção; a tabela com cabeçalho; texto, uma linha por parágrafo ou item ----
def xlsx
  pacote = Axlsx::Package.new
  negrito = pacote.workbook.styles.add_style(b: true)
  secoes.each do |secao|
    nome = secao['titulo'][0, 31]
    pacote.workbook.add_worksheet(name: nome) do |aba|
      secao['blocos'].each do |bloco|
        if bloco['tabela']
          aba.add_row(bloco['tabela']['cabecalho'], style: negrito)
          bloco['tabela']['linhas'].each { |linha| aba.add_row(linha) }
        else
          Array(bloco['paragrafo'] || bloco['lista']).each { |texto| aba.add_row([texto]) }
        end
      end
    end
  end
  pacote.serialize(File.join(SAIDA, 'formatos.xlsx'))
end

# ---- CSV: o "CSV UTF-8" do Excel em português (#3536) — uma aba só, ponto e vírgula, marca de ordem; o título de cada
# seção numa linha, a tabela com cabeçalho e uma linha vazia entre as seções ----
def csv
  linhas = [[CONTEUDO['titulo']], []]
  secoes.each do |secao|
    linhas << [secao['titulo']]
    secao['blocos'].each do |bloco|
      if bloco['tabela']
        linhas << bloco['tabela']['cabecalho']
        linhas.concat(bloco['tabela']['linhas'])
      else
        Array(bloco['paragrafo'] || bloco['lista']).each { |texto| linhas << [texto] }
      end
    end
    linhas << []
  end
  tabela = CSV.generate(col_sep: ';') { |saida| linhas.each { |linha| saida << linha } }
  File.write(File.join(SAIDA, 'formatos.csv'), "\uFEFF#{tabela}")
end

# ---- PDF (controle): título maior, subtítulo em negrito, lista com marcador, tabela com cabeçalho em negrito ----
def pdf
  Prawn::Document.generate(File.join(SAIDA, 'formatos.pdf'), page_size: 'A4', margin: 56) do |doc|
    doc.text CONTEUDO['titulo'], size: 18, style: :bold
    doc.move_down 12
    secoes.each do |secao|
      doc.move_down 8
      doc.text secao['titulo'], size: 14, style: :bold
      doc.move_down 6
      secao['blocos'].each do |bloco|
        if bloco['paragrafo']
          doc.text bloco['paragrafo'], size: 10, leading: 2
        elsif bloco['lista']
          bloco['lista'].each { |item| doc.text "• #{item}", size: 10, indent_paragraphs: 12 }
        else
          doc.table([bloco['tabela']['cabecalho'], *bloco['tabela']['linhas']], header: true, cell_style: { size: 9 }) do |tabela|
            tabela.row(0).font_style = :bold
          end
        end
        doc.move_down 6
      end
    end
  end
end

%i[txt md json docx pptx xlsx csv pdf].each do |formato|
  send(formato)
  puts "#{formato}: #{File.size(File.join(SAIDA, "formatos.#{formato}"))} bytes"
end
# rubocop:enable Metrics/AbcSize, Metrics/MethodLength, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Layout/LineLength
