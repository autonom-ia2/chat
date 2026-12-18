require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Processors::Xlsx do
  subject(:processor) { described_class.new(source) }

  # Fonte com anexo ActiveStorage falso: with_tempfile (real) escreve o download num tempfile.
  # ActiveStorage delega #download dinamicamente (method_missing -> blob); verified double não o vê.
  let(:source) { double('source', reference: 'planilha.xlsx', source_type: 'xlsx', file: file) } # rubocop:disable RSpec/VerifiedDoubles
  let(:file) { anexo_de_teste(planilha) }
  # Uma planilha de verdade: o teto do tamanho descomprimido lê o zip antes do Roo (stubado nos exemplos de texto).
  let(:planilha) { Axlsx::Package.new.tap { |pacote| pacote.workbook.add_worksheet { |aba| aba.add_row(%w[a b]) } }.to_stream.read }

  # A planilha de verdade, uma aba por par nome => linhas.
  def planilha_de(abas)
    Axlsx::Package.new.tap do |pacote|
      abas.each { |nome, linhas| pacote.workbook.add_worksheet(name: nome) { |aba| linhas.each { |linha| aba.add_row(linha) } } }
    end.to_stream.read
  end

  # A planilha com o XML da aba escrito à mão: a célula em qualquer coluna e linha (o Axlsx só escreve em sequência).
  def planilha_com_xml(linhas)
    planilha_com_aba('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' \
                     "<sheetData>#{linhas}</sheetData></worksheet>")
  end

  def planilha_com_aba(xml)
    molde = Zip::InputStream.open(StringIO.new(planilha)) do |entrada|
      [].tap { |entradas| while (entry = entrada.get_next_entry) do entradas << [entry.name, entrada.read] end }
    end
    Zip::OutputStream.write_buffer do |saida|
      molde.each do |nome, conteudo|
        saida.put_next_entry(nome)
        saida.write(nome == 'xl/worksheets/sheet1.xml' ? xml : conteudo)
      end
    end.string
  end

  def celula(ref, texto) = %(<c r="#{ref}" t="inlineStr"><is><t>#{texto}</t></is></c>)

  describe '#extract' do
    it 'prefixes each sheet block with the sheet name as a markdown heading' do
      entregar_no_anexo(file, planilha_de('Produtos' => [%w[sku preco], %w[NB-15 4999]]))

      expect(processor.extract).to eq("## Produtos\nsku | preco\nNB-15 | 4999")
    end

    it 'keeps sheet context across multiple sheets' do
      entregar_no_anexo(file, planilha_de('Frete' => [['gratis acima de 200']], 'Trocas' => [['ate 7 dias']]))

      expect(processor.extract.split("\n")).to eq(['## Frete', 'gratis acima de 200', '## Trocas', 'ate 7 dias'])
    end

    it 'skips empty sheets so no orphan heading is emitted' do
      entregar_no_anexo(file, planilha_de('Vazia' => [], 'Dados' => [['x']]))

      expect(processor.extract).to eq("## Dados\nx")
    end

    # #3541 — a planilha que, expandida, passa do teto não chega ao Roo (zip-bomb por link ou pela tela).
    it 'refuses a spreadsheet that expands beyond the cap, before roo opens it' do
      stub_const("#{described_class}::MAX_DECOMPRESSED_BYTES", 10)
      allow(Roo::Spreadsheet).to receive(:open)

      expect { processor.extract }.to raise_error(described_class::ExtractionError, 'xlsx_too_large')
      expect(Roo::Spreadsheet).not_to have_received(:open)
    end

    # #3998 — a planilha de poucos KB com uma célula em A1 e outra em XFD1048576 (grade de bilhões) é lida pelas células que
    # existem, linha a linha, em vez de falhar inteira.
    it 'reads a sheet whose grid is huge by the cells it has' do
      entregar_no_anexo(file, planilha_com_xml(%(<row r="1">#{celula('A1', 'começo')}</row>) +
                                               %(<row r="1048576">#{celula('XFD1048576', 'fim')}</row>)))

      expect(processor.extract).to eq("## Sheet1\ncomeço\nfim")
    end

    # #3998 — a planilha grande entra até o teto de caracteres, na última linha inteira, e o dono é avisado até onde foi lida.
    it 'stops at the character cap on the last whole line and tells the owner where it stopped', :aggregate_failures do
      stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 40)
      fonte = Struct.new(:reference, :source_type, :file, :paginas_de_fora, keyword_init: true)
                    .new(reference: 'planilha.xlsx', source_type: 'xlsx', file: file)
      entregar_no_anexo(file, planilha_de('Planos' => [%w[Ouro 90], %w[Prata 60], %w[Bronze 30], %w[Cobre 10], %w[Ferro 5]]))

      texto = described_class.new(fonte).extract

      expect(texto).to eq("## Planos\nOuro | 90\nPrata | 60")
      expect(fonte.paginas_de_fora).to eq('unidade' => 'parte', 'ate' => 'Prata, 60')
    end

    # O texto que chega exatamente ao teto, com mais linhas depois: a leitura continua, e o corte e o aviso acontecem.
    it 'still tells the owner when the text read so far is exactly at the cap and more rows follow' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 40)
      fonte = Struct.new(:reference, :source_type, :file, :paginas_de_fora, keyword_init: true)
                    .new(reference: 'planilha.xlsx', source_type: 'xlsx', file: file)
      entregar_no_anexo(file, planilha_de('Planos' => [%w[Ouro 90], ['Prata', 600_000_000_000], %w[Bronze 30]]))

      expect([described_class.new(fonte).extract, fonte.paginas_de_fora])
        .to eq(["## Planos\nOuro | 90\nPrata | 600000000000", { 'unidade' => 'parte', 'ate' => 'Prata, 600000000000' }])
    end

    # #3998 — o XML que a leitura em fluxo do Roo não lê (o prefixo de alguns sistemas, a célula sem `r`): a aba é montada pelo
    # Roo, como antes, e o texto sai o mesmo.
    {
      'with a prefix on every element' =>
        '<x:worksheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><x:sheetData>' \
        '<x:row r="1"><x:c r="A1" t="inlineStr"><x:is><x:t>placa</x:t></x:is></x:c><x:c r="B1"><x:v>2024</x:v></x:c></x:row>' \
        '</x:sheetData></x:worksheet>',
      'with cells without their reference' =>
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>' \
        '<row><c t="inlineStr"><is><t>placa</t></is></c><c><v>2024</v></c></row></sheetData></worksheet>'
    }.each do |como, xml|
      it "reads the sheet written #{como}" do
        entregar_no_anexo(file, planilha_com_aba(%(<?xml version="1.0" encoding="UTF-8"?>#{xml})))

        expect(processor.extract).to eq("## Sheet1\nplaca | 2024")
      end
    end

    it 'says a file that is not a zip did not open' do
      entregar_no_anexo(file, 'xlsx-bytes')

      expect { processor.extract }.to raise_error(described_class::ExtractionError, /xlsx_parse_failed/)
    end

    it 'raises ExtractionError when roo fails to parse' do
      # Arrange
      allow(Roo::Spreadsheet).to receive(:open).and_raise(Roo::Error.new('boom'))

      # Act / Assert
      expect { processor.extract }.to raise_error(described_class::ExtractionError, /xlsx_parse_failed/)
    end
  end
end
