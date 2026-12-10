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

    # #3618: o "Unicode" do Bloco de Notas (UTF-16) passava por UTF-8 "válido", com um byte zero ao lado de cada letra.
    context 'with a UTF-16 file' do
      let(:texto) { "Proteção contra roubo.\nCobertura até R$ 50 mil – sem carência.\n" }

      it 'reads little-endian with the byte order mark (Notepad "Unicode")' do
        stub_bytes("\xFF\xFE".b + texto.encode('UTF-16LE').b)

        expect(processor.extract).to eq(texto)
      end

      it 'reads big-endian with the byte order mark' do
        stub_bytes("\xFE\xFF".b + texto.encode('UTF-16BE').b)

        expect(processor.extract).to eq(texto)
      end

      it 'reads little-endian without the mark, by where the zero bytes fall' do
        stub_bytes(texto.encode('UTF-16LE').b)

        expect(processor.extract).to eq(texto)
      end

      it 'reads big-endian without the mark' do
        stub_bytes(texto.encode('UTF-16BE').b)

        expect(processor.extract).to eq(texto)
      end
    end

    it 'drops the UTF-8 byte order mark' do
      stub_bytes("\xEF\xBB\xBF".b + 'Proteção contra roubo.'.b)

      expect(processor.extract).to eq('Proteção contra roubo.')
    end

    it 'reads a UTF-8 file with the byte order mark as UTF-8 even with zero bytes in it' do
      stub_bytes("\xEF\xBB\xBF".b + "A,B\n\u0000\u0000C,D\n".b)

      expect(processor.extract).to eq("A,B\n\u0000\u0000C,D\n")
    end

    it 'does not take zero bytes spread on both sides for UTF-16' do
      stub_bytes("A\u0000\u0000B\u0000\u0000C\n".b)

      expect(processor.extract).to eq("A\u0000\u0000B\u0000\u0000C\n")
    end

    it 'does not take a UTF-8 file with a stray zero byte for UTF-16' do
      stub_bytes("Proteção contra roubo e furto, cobertura até R$ 50 mil.\u0000\n".b)

      expect(processor.extract).to eq("Proteção contra roubo e furto, cobertura até R$ 50 mil.\u0000\n")
    end
  end

  # #3618 (PR 2c, #3536) — com a flag, o TXT entrega blocos de parágrafo ao corte por seção, sem adivinhar título.
  describe 'the blocks of a txt material' do
    let(:account) { create(:account) }
    let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
    let(:fonte) do
      Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
            .new(reference: 'clinica.txt', source_type: 'txt', file: file, account: account, agent: agente)
    end

    def blocos_de(texto)
      allow(file).to receive(:download).and_return(texto.b)
      lido = described_class.new(fonte).extract
      [lido, fonte.blocos]
    end

    it 'gives no blocks with the flag off and returns the same text' do
      lido, blocos = blocos_de("CLINICA VIDA\n\nAtendemos de segunda a sexta.\n")

      expect(lido).to eq("CLINICA VIDA\n\nAtendemos de segunda a sexta.\n")
      expect(blocos).to be_nil
    end

    context 'with the flag on' do
      before { account.enable_features!('rag_corte_formatos') }

      it 'makes one paragraph per group of lines between blank lines, with no guessed title' do
        lido, blocos = blocos_de("CLINICA VIDA\n\n  Atendemos de segunda a sexta.\r\nDas 8h as 18h.\n\n\n\nConvenios: Unimed e Amil.\n")

        expect(lido).to eq("CLINICA VIDA\n\n  Atendemos de segunda a sexta.\r\nDas 8h as 18h.\n\n\n\nConvenios: Unimed e Amil.\n")
        expect(blocos).to eq([{ tipo: :paragrafo, texto: 'CLINICA VIDA' },
                              { tipo: :paragrafo, texto: "Atendemos de segunda a sexta.\nDas 8h as 18h." },
                              { tipo: :paragrafo, texto: 'Convenios: Unimed e Amil.' }])
      end

      it 'splits a paragraph longer than a chunk line by line' do
        linhas = Array.new(60) { |indice| "Plano #{indice}: consulta, exame e retorno em ate 30 dias." }
        _, blocos = blocos_de(linhas.join("\n"))

        expect(blocos.size).to eq(60)
        expect(blocos.first).to eq({ tipo: :paragrafo, texto: linhas.first })
      end

      it 'cuts the material by paragraph in the section cut' do
        _, blocos = blocos_de("Atendemos de segunda a sexta.\n\nConvenios: Unimed e Amil.\n")
        trechos = Autonomia::Agents::Knowledge::CortePorSecao.new(blocos, documento: 'clinica').trechos

        expect(trechos.pluck(:text)).to eq(["clinica\n\nAtendemos de segunda a sexta.\n\nConvenios: Unimed e Amil."])
      end
    end
  end
end
