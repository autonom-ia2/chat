require 'rails_helper'

RSpec.describe Autonomia::Agents::Knowledge::Processors::Text do
  subject(:processor) { described_class.new(source) }

  let(:source) { double('source', file: file, source_type: source_type) } # rubocop:disable RSpec/VerifiedDoubles
  let(:file) { double('attachment', attached?: true) } # rubocop:disable RSpec/VerifiedDoubles
  let(:source_type) { 'txt' }

  def stub_bytes(bytes)
    allow(file).to receive(:download).and_return(bytes)
  end

  describe '#extract' do
    it 'reads a UTF-8 file as is' do
      stub_bytes('Proteção contra roubo e furto.'.b)

      expect(processor.extract).to eq('Proteção contra roubo e furto.')
    end

    # #3531: TXT salvo no Windows (Windows-1252) perdia todos os acentos ("Proteção" virava "Proteo").
    it 'converts a Windows-1252 file to UTF-8 keeping the accents' do
      stub_bytes('Proteção contra roubo, cobertura até R$ 50 mil – sem carência.'.encode('Windows-1252').b)

      text = processor.extract

      expect(text).to eq('Proteção contra roubo, cobertura até R$ 50 mil – sem carência.')
      expect(text.encoding).to eq(Encoding::UTF_8)
      expect(text).to be_valid_encoding
    end

    context 'with a markdown file' do
      let(:source_type) { 'md' }

      it 'converts Windows-1252 and still strips the markdown' do
        stub_bytes("# Condições\n**Atenção** à carência.".encode('Windows-1252').b)

        expect(processor.extract).to eq("Condições\nAtenção à carência.")
      end
    end

    it 'converts only the broken lines of a mostly UTF-8 file' do
      stub_bytes("Proteção contra roubo.\n".b + "Cobertura até R$ 50 mil.\n".encode('Windows-1252').b)

      expect(processor.extract).to eq("Proteção contra roubo.\nCobertura até R$ 50 mil.\n")
    end
  end
end
