# #1431 (PR 2b, #3536) — gera as duas bases sintéticas do 2b em script/rag_placar/bases/, com empresas fictícias:
# - csv.csv: a tabela de preços de um pet shop como o Excel em português salva (ponto e vírgula, vírgula decimal,
#   Windows-1252), com linhas de título acima das tabelas, três tabelas separadas por linha vazia, uma célula vazia no
#   meio e observações soltas no fim;
# - pptx.pptx: a apresentação de uma escola de idiomas, com título em cada slide (menos um), tópicos, duas tabelas com
#   a primeira linha marcada como cabeçalho e notas do apresentador. É montada à mão, como no pptx_blocos_spec: tem as
#   partes que o leitor lê (presentation.xml, slides, relações e notas), não o tema nem os layouts do PowerPoint.
#
#   ruby script/rag_placar/gerar_bases_2b.rb
#
# Só Ruby e rubyzip. Gabaritos em docs/audit/2026-12-09-rag-pr2b/gabaritos/.
require 'zip'

BASES = File.expand_path('bases', __dir__)

CSV_LINHAS = [
  'PATAS & CIA PET SHOP',
  'TABELA DE PREÇOS - DEZEMBRO/2026',
  'Valores em reais. Atendimento de terça a domingo, das 8h às 18h.',
  '',
  'Serviço;Porte;Preço (R$);Duração (min)',
  'Banho;Pequeno;45,00;60',
  'Banho;Médio;60,00;75',
  'Banho;Grande;85,00;90',
  'Banho e tosa higiênica;Pequeno;65,00;90',
  'Banho e tosa higiênica;Médio;80,00;100',
  'Banho e tosa higiênica;Grande;110,00;120',
  'Tosa na máquina;Pequeno;75,00;100',
  'Tosa na máquina;Médio;95,00;110',
  'Tosa na máquina;Grande;130,00;140',
  'Tosa na tesoura;Pequeno;95,00;120',
  'Tosa na tesoura;Médio;120,00;150',
  'Tosa na tesoura;Grande;160,00;180',
  'Hidratação de pelos;Pequeno;35,00;30',
  'Hidratação de pelos;Médio;45,00;40',
  'Hidratação de pelos;Grande;60,00;50',
  'Banho medicamentoso;Pequeno;70,00;75',
  'Banho medicamentoso;Médio;90,00;90',
  'Banho medicamentoso;Grande;120,00;110',
  'Corte de unhas;Todos;20,00;15',
  'Limpeza de ouvidos;Todos;18,00;15',
  'Escovação de dentes;Todos;25,00;20',
  'Desembolo de nós;Todos;40,00 a cada 30 min;30',
  'Táxi dog (até 5 km);Todos;25,00;',
  'Táxi dog (de 5 a 10 km);Todos;40,00;',
  '',
  'VACINAS',
  'Vacina;Espécie;Doses;Preço por dose (R$);Observação',
  'V10;Cão;3 doses no filhote e reforço anual;95,00;Aplicada pelo veterinário da loja',
  'Antirrábica;Cão e gato;1 dose anual;60,00;Campanha gratuita da prefeitura em agosto',
  'V4 felina;Gato;2 doses no filhote e reforço anual;110,00;Aplicada pelo veterinário da loja',
  'Gripe canina;Cão;1 dose anual;120,00;Recomendada para cães que frequentam creche',
  'Giárdia;Cão;2 doses e reforço anual;105,00;',
  'Leishmaniose;Cão;3 doses e reforço anual;180,00;Exige exame negativo antes da primeira dose',
  '',
  'PACOTES MENSAIS',
  'Pacote;Inclui;Pequeno;Médio;Grande',
  'Pacote 4 banhos;4 banhos no mês;160,00;215,00;300,00',
  'Pacote 4 banhos + 1 tosa;4 banhos e 1 tosa na máquina no mês;220,00;290,00;400,00',
  'Pacote filhote;2 banhos e 1 corte de unhas, até 6 meses de idade;95,00;;',
  '',
  'Obs: o pacote vale 30 dias a partir do primeiro banho e não acumula para o mês seguinte.',
  'Obs: cães agressivos são atendidos só com focinheira, com taxa de manejo de 20,00.',
  'Cancelamento com menos de 2 horas de antecedência: cobrança de 50% do serviço.'
].freeze

def gerar_csv
  texto = "#{CSV_LINHAS.join("\r\n")}\r\n"
  File.binwrite(File.join(BASES, 'csv.csv'), texto.encode('Windows-1252'))
end

ESPACOS = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' \
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" ' \
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'.freeze
REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'.freeze

def esc(texto) = texto.encode(xml: :text)

def paragrafos(textos) = textos.map { |texto| "<a:p><a:r><a:t>#{esc(texto)}</a:t></a:r></a:p>" }.join

def caixa(textos, reservado: nil)
  ph = reservado ? %(<p:nvPr><p:ph type="#{reservado}"/></p:nvPr>) : '<p:nvPr/>'
  %(<p:sp><p:nvSpPr><p:cNvPr id="2" name="Caixa"/><p:cNvSpPr/>#{ph}</p:nvSpPr><p:spPr/>) +
    %(<p:txBody><a:bodyPr/><a:lstStyle/>#{paragrafos(Array(textos))}</p:txBody></p:sp>)
end

def tabela(linhas)
  celula = ->(texto) { "<a:tc><a:txBody><a:bodyPr/>#{paragrafos([texto])}</a:txBody></a:tc>" }
  corpo = linhas.map { |linha| %(<a:tr h="370840">#{linha.map(&celula).join}</a:tr>) }
  %(<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="3" name="Tabela"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>) +
    %(<p:xfrm/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">) +
    %(<a:tbl><a:tblPr firstRow="1" bandRow="1"/>#{corpo.join}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>)
end

def slide(formas)
  %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sld #{ESPACOS}><p:cSld><p:spTree>) +
    %(<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>#{formas.join}</p:spTree></p:cSld></p:sld>)
end

def notas(texto)
  formas = "#{caixa(['1'], reservado: 'sldNum')}#{caixa([texto], reservado: 'body')}"
  %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:notes #{ESPACOS}><p:cSld><p:spTree>) +
    %(<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>#{formas}</p:spTree></p:cSld></p:notes>)
end

def relacoes(pares)
  corpo = pares.map { |id, tipo, alvo| %(<Relationship Id="#{id}" Type="#{REL}/#{tipo}" Target="#{alvo}"/>) }.join
  %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">#{corpo}</Relationships>)
end

SLIDES = [
  { formas: [caixa('Fala Mundo Idiomas', reservado: 'ctrTitle'), caixa('Apresentação dos cursos de 2027', reservado: 'subTitle')],
    notas: 'Escola fundada em 2009, com 3 unidades em Curitiba e mais de 1.200 alunos.' },
  { formas: [caixa('Cursos', reservado: 'title'),
             caixa(['Inglês: do básico ao avançado, em 6 níveis de um semestre cada',
                    'Espanhol: 4 níveis de um semestre cada',
                    'Francês: 4 níveis, com turmas só aos sábados',
                    'Inglês para negócios: módulo de 3 meses para quem já concluiu o nível 4 de inglês',
                    'Kids (7 a 11 anos): inglês com aulas lúdicas de 1 hora'], reservado: 'body')] },
  { formas: [caixa('Mensalidades 2027', reservado: 'title'),
             tabela([['Curso', 'Aulas por semana', 'Mensalidade', 'Material didático'],
                     ['Inglês regular', '2 aulas de 1h30', 'R$ 389,00', 'R$ 280,00 por semestre'],
                     ['Espanhol', '2 aulas de 1h30', 'R$ 349,00', 'R$ 240,00 por semestre'],
                     ['Francês', '1 aula de 3h', 'R$ 369,00', 'R$ 260,00 por semestre'],
                     ['Inglês para negócios', '2 aulas de 1h30', 'R$ 459,00', 'incluso na mensalidade'],
                     ['Kids', '2 aulas de 1h', 'R$ 299,00', 'R$ 190,00 por semestre'],
                     ['Aula particular', 'sob agendamento', 'R$ 120,00 por hora', 'não se aplica']])],
    notas: 'A matrícula custa R$ 150,00 e é isenta para quem paga o semestre à vista.' },
  { formas: [caixa('Descontos', reservado: 'title'),
             caixa(['Irmãos: 10% de desconto para o segundo irmão matriculado',
                    'Pagamento do semestre à vista: 8% de desconto e isenção da matrícula',
                    'Ex-alunos que voltam em até 1 ano: matrícula grátis',
                    'Os descontos não se acumulam: vale sempre o maior'], reservado: 'body')] },
  { formas: [caixa('Turmas e horários', reservado: 'title'),
             tabela([%w[Unidade Manhã Tarde Noite Sábado],
                     ['Centro', '8h às 9h30', '14h às 15h30', '19h às 20h30', '9h às 12h'],
                     ['Batel', '9h às 10h30', 'sem turma', '18h30 às 20h', '9h às 12h'],
                     ['Portão', 'sem turma', '15h às 16h30', '19h30 às 21h', 'sem turma']])] },
  { formas: [caixa('Nivelamento e certificado', reservado: 'title'),
             caixa(['Teste de nivelamento gratuito e online, de 40 minutos',
                    'Certificado ao fim de cada nível, com frequência mínima de 75%',
                    'Preparatório para TOEFL e IELTS: turma de 10 semanas, R$ 1.290,00 à vista'], reservado: 'body')] },
  { formas: [caixa('Faltas, reposição e cancelamento', reservado: 'title'),
             caixa(['Até 2 reposições de aula por semestre, agendadas com 48 horas de antecedência',
                    'Trancamento da matrícula por até 6 meses, sem custo',
                    'Cancelamento com aviso de 30 dias e multa de 10% sobre as mensalidades que faltam',
                    'Aula perdida sem aviso não é reposta'], reservado: 'body')],
    notas: 'Falta por doença, com atestado, tem reposição que não conta no limite do semestre.' },
  { formas: [caixa(['WhatsApp da secretaria: (41) 3333-0000',
                    'Secretaria de segunda a sexta, das 8h às 21h, e no sábado das 8h às 12h',
                    'Unidade Centro: Rua das Flores, 1000 - Centro'])] },
  { formas: [caixa('Perguntas frequentes', reservado: 'title'),
             caixa(['Posso trocar de turma no meio do semestre? Sim, se houver vaga numa turma do mesmo nível.',
                    'Tem aula online? Sim: as turmas da noite podem ser assistidas ao vivo pela internet.',
                    'Idade mínima: 7 anos no Kids e 12 anos nos cursos regulares.'], reservado: 'body')] }
].freeze

TIPO_DO_SLIDE = 'application/vnd.openxmlformats-officedocument.presentationml.slide+xml'.freeze
TIPO_DA_APRESENTACAO = 'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml'.freeze
TIPO_DAS_RELACOES = 'application/vnd.openxmlformats-package.relationships+xml'.freeze

def tipos_do_pacote
  slides = SLIDES.each_index.map { |indice| %(<Override PartName="/ppt/slides/slide#{indice + 1}.xml" ContentType="#{TIPO_DO_SLIDE}"/>) }
  [%(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">),
   %(<Default Extension="xml" ContentType="application/xml"/><Default Extension="rels" ContentType="#{TIPO_DAS_RELACOES}"/>),
   %(<Override PartName="/ppt/presentation.xml" ContentType="#{TIPO_DA_APRESENTACAO}"/>#{slides.join}</Types>)].join
end

def apresentacao
  ids = SLIDES.each_index.map { |indice| %(<p:sldId id="#{256 + indice}" r:id="rId#{indice + 1}"/>) }
  %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:presentation #{ESPACOS}><p:sldIdLst>#{ids.join}</p:sldIdLst></p:presentation>)
end

def relacoes_da_apresentacao
  relacoes(SLIDES.each_index.map { |indice| ["rId#{indice + 1}", 'slide', "slides/slide#{indice + 1}.xml"] })
end

# As partes do pacote, na ordem: nome no zip => conteúdo.
def partes_do_pptx
  partes = { '[Content_Types].xml' => tipos_do_pacote, '_rels/.rels' => relacoes([%w[rId1 officeDocument ppt/presentation.xml]]),
             'ppt/presentation.xml' => apresentacao, 'ppt/_rels/presentation.xml.rels' => relacoes_da_apresentacao }
  SLIDES.each_with_index do |dados, indice|
    numero = indice + 1
    partes["ppt/slides/slide#{numero}.xml"] = slide(dados[:formas])
    next unless dados[:notas]

    partes["ppt/slides/_rels/slide#{numero}.xml.rels"] = relacoes([['rId2', 'notesSlide', "../notesSlides/notesSlide#{numero}.xml"]])
    partes["ppt/notesSlides/notesSlide#{numero}.xml"] = notas(dados[:notas])
  end
  partes
end

def gerar_pptx
  caminho = File.join(BASES, 'pptx.pptx')
  FileUtils.rm_f(caminho)
  Zip::File.open(caminho, create: true) do |zip|
    partes_do_pptx.each { |nome, conteudo| zip.get_output_stream(nome) { |saida| saida.write(conteudo) } }
  end
end

require 'fileutils'
gerar_csv
gerar_pptx
puts 'bases/csv.csv e bases/pptx.pptx gerados'
