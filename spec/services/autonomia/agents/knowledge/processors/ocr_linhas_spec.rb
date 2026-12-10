require 'rails_helper'

# #3535 — a página lida pelo OCR vira as mesmas linhas do PDF digitado (posição em pontos, um trecho por palavra), para o
# escaneado, a página de imagem do PDF misto e a foto passarem pelas regras de título, parágrafo e tabela. hOCR
# sintético no formato do tesseract (HocrHelpers).
RSpec.describe Autonomia::Agents::Knowledge::Processors::OcrLinhas do
  let(:a_300_dpi) { 300 / 72.0 }

  # O texto e os blocos das páginas, pelo mesmo caminho do PdfOcr e da Foto.
  def leitura(*hocrs, por_ponto: a_300_dpi)
    lidas = hocrs.map { |hocr| described_class.da_pagina(hocr, por_ponto: por_ponto) }
    linhas = described_class.do_documento(lidas.pluck(:linhas))
    folhas = lidas.pluck(:folha)
    leitor = Class.new do
      include Autonomia::Agents::Knowledge::Processors::PdfParagrafos
      include Autonomia::Agents::Knowledge::Processors::PdfBlocos
      include Autonomia::Agents::Knowledge::Processors::PdfTabelas

      def gastar!(texto) = texto
    end.new
    [leitor.send(:textos_das_linhas, linhas, folhas) { '' }.join, leitor.send(:blocos_das_linhas, linhas, folhas)]
  end

  it 'reads each line in points, with one stretch per word and the sheet of the page' do
    lida = described_class.da_pagina(hocr_de('Pastel de carne'), por_ponto: a_300_dpi)

    linha = lida[:linhas].sole
    expect(linha).to include(texto: 'Pastel de carne', fonte: Set['ocr'], fonte_principal: 'ocr', ocr: true)
    expect(linha[:trechos].pluck(:texto)).to eq(%w[Pastel de carne])
    expect(linha[:trechos].first[:x]).to be_within(0.01).of(72) # 300 px a 300 DPI
    expect(linha[:y]).to be_within(0.01).of((3508 - 380) / a_300_dpi)
    expect(linha[:letra]).to be_within(0.01).of(46 / a_300_dpi)
    expect(lida[:folha]).to eq([0, 3508 / a_300_dpi])
  end

  it 'reads a page without words as no line and no sheet' do
    expect(described_class.da_pagina(hocr_pagina([]), por_ponto: 1.0)).to eq(linhas: [], folha: nil)
  end

  # O tesseract lê cada coluna da tabela como um bloco: as palavras na mesma altura voltam a ser a fileira, e cada coluna
  # fica na posição dela (o PdfTabelas separa as células pelo vão).
  it 'puts back together a table row that tesseract read column by column' do
    filas = [%w[Plano Consulta Mensal], ['Basico', 'R$ 80,00', 'R$ 149,00'], ['Ouro', 'R$ 60,00', 'R$ 249,00']]
    linhas = [{ base: 380, letra: 46, palavras: palavras_em_fila('TABELA DE PRECOS DOS PLANOS', 300, 46) }]
    filas.each_with_index do |fila, numero|
      fila.each_with_index do |celula, coluna|
        linhas << { base: 520 + (numero * 80) + coluna, letra: 46, palavras: palavras_em_fila(celula, 300 + (coluna * 700), 46) }
      end
    end

    _, blocos = leitura(hocr_pagina(linhas))

    expect(blocos.find { |bloco| bloco[:tipo] == :tabela }[:itens])
      .to eq(['Plano | Consulta | Mensal', 'Basico | R$ 80,00 | R$ 149,00', 'Ouro | R$ 60,00 | R$ 249,00'])
  end

  # Folha escaneada torta: cada linha é medida na borda esquerda da folha, e o preço não cai na fileira de baixo.
  it 'keeps each row of a tilted sheet in its own line' do
    tortas = [400, 480].map { |base| { base: base, letra: 46, inclinacao: 0.08, palavras: [[300, 'Pastel'], [1300, 'R$'], [1420, '8,00']] } }

    expect(described_class.da_pagina(hocr_pagina(tortas), por_ponto: 1.0)[:linhas].pluck(:texto)).to eq(['Pastel R$ 8,00'] * 2)
  end

  it 'puts back in its row the price column of a tilted sheet' do
    colunas = [{ base: 400, letra: 46, inclinacao: 0.03, palavras: [[300, 'Pastel']] },
               { base: 430, letra: 46, inclinacao: 0.03, palavras: [[1300, 'R$'], [1420, '8,00']] }]

    expect(described_class.da_pagina(hocr_pagina(colunas), por_ponto: 1.0)[:linhas].pluck(:texto)).to eq(['Pastel R$ 8,00'])
  end

  # No cardápio com uma linha em branco entre os itens, cada item é curto e espaçado: nenhum é título.
  it 'does not read as titles the short spaced items of a list' do
    itens = (1..6).map { |numero| "Item #{numero} da casa R$ #{numero}0,00" }.join("\n\n")

    _, blocos = leitura(hocr_de("CARDAPIO DA CASA COM TEXTO LONGO PARA MARGEM E MAIS PALAVRAS AQUI\n\n#{itens}"))

    expect(blocos.pluck(:tipo)).not_to include(:titulo)
  end

  # O título isolado bem maior que o corpo mantém a letra e fica acima do título do tamanho do corpo.
  it 'keeps a large isolated title above a body-size isolated title' do
    corpo = ['O texto do corpo segue por varias linhas com palavras suficientes para a margem',
             'e continua aqui com mais palavras ate chegar perto da margem direita da folha']
    roteiro = [['Primeira linha de abertura do documento com palavras ate a margem direita aqui', 46, 80], [corpo[0], 46, 80],
               [corpo[1], 46, 80], ['SECAO 2', 80, 160], [corpo[0], 46, 160], [corpo[1], 46, 80], ['CLAUSULA 2.1', 46, 140],
               [corpo[0], 46, 140], [corpo[1], 46, 80]]
    base = 300
    linhas = roteiro.map { |texto, letra, espaco| { base: base += espaco, letra: letra, palavras: palavras_em_fila(texto, 300, letra) } }

    _, blocos = leitura(hocr_pagina(linhas))

    expect(blocos.select { |bloco| bloco[:tipo] == :titulo }.map { |bloco| bloco.slice(:texto, :nivel) })
      .to eq([{ texto: 'SECAO 2', nivel: 1 }, { texto: 'CLAUSULA 2.1', nivel: 2 }])
  end

  # A borda da folha vira "|" ou "-" de confiança baixa; a palavra com letra ou algarismo fica, mesmo de confiança baixa.
  it 'drops the low-confidence marks without letters and keeps low-confidence words' do
    linha = [{ base: 400, letra: 46, palavras: [[300, 'Pastel', 95], [600, '|', 30], [700, 'escrito.', 9], [1000, '-', 20], [1100, '8', 40]] }]

    expect(described_class.da_pagina(hocr_pagina(linha), por_ponto: 1.0)[:linhas].pluck(:texto)).to eq(['Pastel escrito. 8'])
  end

  # O título do mesmo tamanho do texto (em negrito no original, e o OCR não vê a fonte) se vê pelo espaço em volta.
  it 'reads the short line with a large space above and below as a title' do
    contrato = <<~TEXTO
      CONTRATO DE PRESTACAO DE SERVICOS EDUCACIONAIS
      A escola oferece cursos de idiomas em turmas de ate 12 alunos, com aulas de 50
      minutos cada uma, duas vezes por semana, no horario escolhido na ficha de
      matricula do aluno, durante um semestre letivo inteiro.

      CLAUSULA 2 - DO PAGAMENTO

      A mensalidade vence no dia 10 de cada mes e pode ser paga por boleto, Pix ou
      cartao de credito, com desconto de 10% ate a data do vencimento e multa de 2%
      depois dela, mais juros de 1% ao mes proporcionais aos dias de atraso.

      CLAUSULA 3 - DO CANCELAMENTO

      O aluno pode cancelar a matricula a qualquer momento, avisando por escrito na
      secretaria com 30 dias de antecedencia, sem multa depois do terceiro mes.
    TEXTO

    texto, blocos = leitura(hocr_de(contrato))

    titulos = blocos.select { |bloco| bloco[:tipo] == :titulo }
    expect(titulos.map { |bloco| bloco.slice(:texto, :nivel) })
      .to eq([{ texto: 'CLAUSULA 2 - DO PAGAMENTO', nivel: 1 }, { texto: 'CLAUSULA 3 - DO CANCELAMENTO', nivel: 1 }])
    expect(texto).to include("letivo inteiro.\n\nCLAUSULA 2 - DO PAGAMENTO\n\nA mensalidade vence")
  end

  # A altura da letra que o tesseract estima varia de linha para linha no mesmo texto: até 20%, é a letra do corpo, e o
  # parágrafo não se parte linha a linha.
  it 'treats the estimated letter size that varies within the noise as the body letter' do
    linhas = [46, 52, 42, 49].each_with_index.map do |letra, numero|
      { base: 400 + (numero * 80), letra: letra, palavras: palavras_em_fila("linha #{numero} do mesmo paragrafo de texto corrido", 300, 46) }
    end

    _, blocos = leitura(hocr_pagina(linhas))

    expect(blocos.sole).to include(tipo: :paragrafo)
  end

  # No PDF misto, o corpo do escaneado (a estimativa do OCR) não pode virar "letra maior" que o corpo do digitado.
  describe '.no_corpo_do_pdf' do
    it 'puts the OCR body letter in the body letter of the text pages, and the other letters in proportion' do
      lidas = [[{ texto: 'o corpo do texto lido pelo OCR', letra: 11, fonte: Set['ocr'], fonte_principal: 'ocr', ocr: true },
                { texto: 'TITULO', letra: 15.4, fonte: Set['ocr'], fonte_principal: 'ocr', ocr: true }]]

      corpo, titulo = described_class.no_corpo_do_pdf(lidas, fonte: 'F1', letra: 10.0).sole

      expect(corpo).to include(letra: 10.0, fonte: Set['F1'], fonte_principal: 'F1')
      expect(titulo[:letra]).to be_within(0.001).of(14)
    end

    it 'keeps the letters when the text pages have no line' do
      lidas = [[{ texto: 'lida', letra: 11, fonte: Set['ocr'], fonte_principal: 'ocr', ocr: true }]]

      expect(described_class.no_corpo_do_pdf(lidas, fonte: nil, letra: 0.0)).to eq(lidas)
    end
  end

  describe '.com_fonte' do
    it 'gives the OCR lines the body font of the text pages, and keeps the others' do
      do_ocr = { texto: 'lida', fonte: Set['ocr'], fonte_principal: 'ocr', ocr: true }
      do_pdf = { texto: 'digitada', fonte: Set['F1'], fonte_principal: 'F1' }

      expect(described_class.com_fonte([do_ocr, do_pdf], 'F1'))
        .to eq([do_ocr.merge(fonte: Set['F1'], fonte_principal: 'F1'), do_pdf])
      expect(described_class.com_fonte([do_ocr], nil)).to eq([do_ocr])
    end
  end
end
