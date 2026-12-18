require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Processors::Xlsx do
  subject(:processor) { described_class.new(source) }

  # Fonte com anexo ActiveStorage falso: with_tempfile (real) escreve o download num tempfile.
  # ActiveStorage delega #download dinamicamente (method_missing -> blob); verified double não o vê.
  let(:source) { double('source', reference: 'planilha.xlsx', source_type: 'xlsx', file: file) } # rubocop:disable RSpec/VerifiedDoubles
  let(:file) { anexo_de_teste(planilha) }
  # Uma planilha de verdade: o teto do tamanho descomprimido lê o zip antes do Roo (stubado nos exemplos de texto).
  let(:planilha) { Axlsx::Package.new.tap { |pacote| pacote.workbook.add_worksheet { |aba| aba.add_row(%w[a b]) } }.to_stream.read }
  let(:book) { instance_double(Roo::Excelx) }

  def stub_book(sheets)
    allow(Roo::Spreadsheet).to receive(:open).and_return(book)
    allow(book).to receive(:sheets).and_return(sheets.keys)
    sheets.each do |name, rows|
      allow(book).to receive(:sheet).with(name).and_return(aba_com(rows))
    end
  end

  def aba_com(rows)
    instance_double(Roo::Excelx, last_row: rows.size.nonzero?, first_row: 1, first_column: 1,
                                 last_column: rows.map(&:size).max.to_i.nonzero? || 1).tap do |aba|
      allow(aba).to receive(:row) { |numero| rows[numero - 1] }
    end
  end

  describe '#extract' do
    it 'prefixes each sheet block with the sheet name as a markdown heading' do
      # Arrange
      stub_book('Produtos' => [%w[sku preco], %w[NB-15 4999]])

      # Act
      result = processor.extract

      # Assert
      expect(result).to eq("## Produtos\nsku | preco\nNB-15 | 4999")
    end

    it 'keeps sheet context across multiple sheets' do
      # Arrange
      stub_book('Frete' => [['gratis acima de 200']], 'Trocas' => [['ate 7 dias']])

      # Act
      lines = processor.extract.split("\n")

      # Assert
      expect(lines).to eq(['## Frete', 'gratis acima de 200', '## Trocas', 'ate 7 dias'])
    end

    it 'skips empty sheets so no orphan heading is emitted' do
      # Arrange
      stub_book('Vazia' => [], 'Dados' => [['x']])

      # Act
      result = processor.extract

      # Assert
      expect(result).to eq("## Dados\nx")
    end

    # #3541 — a planilha que, expandida, passa do teto não chega ao Roo (zip-bomb por link ou pela tela).
    it 'refuses a spreadsheet that expands beyond the cap, before roo opens it' do
      stub_const("#{described_class}::MAX_DECOMPRESSED_BYTES", 10)
      allow(Roo::Spreadsheet).to receive(:open)

      expect { processor.extract }.to raise_error(described_class::ExtractionError, 'xlsx_too_large')
      expect(Roo::Spreadsheet).not_to have_received(:open)
    end

    # #3991 — a planilha de poucos KB com uma célula em A1 e outra em XFD1048576: a grade é conferida antes de montar linha.
    it 'refuses a sheet whose grid is too large, without building its rows', :aggregate_failures do
      allow(Roo::Spreadsheet).to receive(:open).and_return(book)
      allow(book).to receive(:sheets).and_return(['Aba'])
      aba = instance_double(Roo::Excelx, first_row: 1, last_row: 1_048_576, first_column: 1, last_column: 16_384)
      allow(aba).to receive(:row)
      allow(book).to receive(:sheet).with('Aba').and_return(aba)

      expect { processor.extract }.to raise_error(described_class::ExtractionError, 'xlsx_too_large')
      expect(aba).not_to have_received(:row)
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
