require 'rails_helper'

# #1426 (tema 4) — a foto mandada na criação vira material da base: o texto dela é lido pelo mesmo OCR do PDF escaneado
# e segue a revisão como qualquer arquivo. Os bytes são conferidos antes do OCR: o tesseract nunca recebe o que não é
# imagem (ele trata texto como lista de arquivos) nem uma bomba de pixels.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Foto do
  subject(:processor) { described_class.new(source) }

  let(:ocr) { Autonomia::Agents::Knowledge::Processors::Ocr }
  let(:png) { Rails.root.join('spec/fixtures/files/autonomia/foto_da_criacao/cardapio-legivel.png').binread }
  let(:bytes) { png }
  # ActiveStorage delega #download dinamicamente (method_missing -> blob); verified double não o vê.
  let(:source) { double('source', reference: 'tabela.png', source_type: 'foto', file: file) } # rubocop:disable RSpec/VerifiedDoubles
  let(:file) { double('attachment', attached?: true, download: bytes) } # rubocop:disable RSpec/VerifiedDoubles

  # Cabeçalho PNG válido que declara largura × altura, sem os pixels.
  def png_declarando(largura, altura)
    ["\x89PNG\r\n\x1a\n", [13].pack('N'), 'IHDR', [largura, altura].pack('NN'), "\x08\x02\x00\x00\x00", "\x00" * 64].map(&:b).join
  end

  it 'is the processor of a foto source' do
    expect(Autonomia::Agents::Knowledge::Processors::Dispatcher.for(source)).to be_a(described_class)
  end

  it 'returns the text read from the photo by OCR' do
    allow(ocr).to receive(:ler_hocr).and_return(hocr_de("  Pastel R$ 8,00\nCaldo de cana R$ 6,00  \n"))

    expect(processor.extract).to eq("Pastel R$ 8,00\nCaldo de cana R$ 6,00")
    expect(ocr).to have_received(:ler_hocr).with(a_string_ending_with('.png'))
  end

  # #3535 — com a flag do corte por estrutura, a foto vai ao corte por seção como o PDF: o título pela letra maior e cada
  # fileira do preço inteira (o tesseract lê a coluna do preço como outro bloco; a posição a põe de volta na fileira).
  context 'with the structure flag on' do
    let(:account) { create(:account).tap { |conta| conta.enable_features!(Autonomia::Agents::Knowledge::Processors::Pdf::FLAG_DO_PDF) } }
    let(:bia) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
    let(:source) do
      double('source', reference: 'cardapio.png', source_type: 'foto', file: file, account: account, agent: bia) # rubocop:disable RSpec/VerifiedDoubles
    end

    it 'gives the photo of a price list to the cut by section as title and whole rows' do
      linhas = [{ base: 200, letra: 70, palavras: palavras_em_fila('CARDAPIO DE MARMITAS', 100, 70) }]
      [['Marmita P', 'R$ 19,90'], ['Marmita M', 'R$ 24,90']].each_with_index do |(nome, preco), numero|
        linhas << { base: 340 + (numero * 80), letra: 46, palavras: palavras_em_fila(nome, 100, 46) }
        linhas << { base: 341 + (numero * 80), letra: 46, palavras: palavras_em_fila(preco, 900, 46) }
      end
      allow(ocr).to receive(:ler_hocr).and_return(hocr_pagina(linhas, folha: [1200, 900]))
      blocos = nil
      allow(source).to receive(:blocos=) { |gravados| blocos = gravados }

      expect(processor.extract).to eq("CARDAPIO DE MARMITAS\n\nMarmita P R$ 19,90\nMarmita M R$ 24,90")
      expect(blocos.first).to eq({ tipo: :titulo, nivel: 1, texto: 'CARDAPIO DE MARMITAS', pagina: 1 })
      expect(blocos.last[:texto]).to eq("Marmita P R$ 19,90\nMarmita M R$ 24,90")
    end
  end

  # X3/X4 — um download só: o disco recebe os bytes conferidos, com a extensão do tipo detectado neles.
  context 'when the client named the photo with another extension' do
    let(:source) { double('source', reference: 'tabela.sh', source_type: 'foto', file: file) } # rubocop:disable RSpec/VerifiedDoubles

    it 'downloads once and writes the checked bytes with the extension of the detected type' do
      gravado = nil
      allow(ocr).to receive(:ler_hocr) do |caminho|
        gravado = [File.extname(caminho), File.binread(caminho)]
        hocr_de('Pastel')
      end

      processor.extract

      expect(file).to have_received(:download).once
      expect(gravado).to eq(['.png', png.b])
    end
  end

  it 'returns empty text for a photo without readable text (the ingestion marks it as not read)' do
    allow(ocr).to receive(:ler_hocr).and_return(hocr_pagina([]))

    expect(processor.extract).to eq('')
  end

  context 'when the bytes are not a photo' do
    let(:bytes) { "/etc/passwd\n/root/.ssh/id_rsa\n" }

    it 'refuses before the OCR (text disguised as png never reaches tesseract)' do
      allow(ocr).to receive(:ler_hocr)

      expect { processor.extract }.to raise_error(described_class::ExtractionError, 'foto_invalida: tipo')
      expect(ocr).not_to have_received(:ler_hocr)
    end
  end

  context 'when the photo declares too many pixels' do
    let(:bytes) { png_declarando(14_000, 14_000) }

    it 'refuses the pixel bomb before the OCR' do
      allow(ocr).to receive(:ler_hocr)

      expect { processor.extract }.to raise_error(described_class::ExtractionError, 'foto_invalida: pixels')
      expect(ocr).not_to have_received(:ler_hocr)
    end
  end

  it 'fails as OCR unavailable when tesseract is missing' do
    allow(ocr).to receive(:ler_hocr).and_raise(ocr::Indisponivel, 'tesseract_missing')

    expect { processor.extract }.to raise_error(described_class::UnsupportedFormat, 'foto_ocr_unavailable')
  end

  it 'fails as not read when tesseract times out on the photo (Q4)' do
    allow(ocr).to receive(:ler_hocr).and_raise(ocr::Falhou, 'tesseract_timeout')

    expect { processor.extract }.to raise_error(described_class::ExtractionError, 'foto_ocr_failed')
  end

  it 'fails as not read when tesseract refuses the file' do
    allow(ocr).to receive(:ler_hocr).and_raise(ocr::Falhou, 'tesseract_exit_1')

    expect { processor.extract }.to raise_error(described_class::ExtractionError, 'foto_ocr_failed')
  end

  # V4 — um PNG de verdade com uma lista de caminhos colada no fim passa como PNG, mas o tesseract (um falso no PATH, que
  # grava o que recebeu) só recebe o arquivo temporário .png, e o temporário some, com sucesso ou com erro.
  context 'with a polyglot PNG followed by a list of paths' do
    let(:pasta) { Dir.mktmpdir }
    let(:bytes) { png + "\n/etc/passwd\n/root/.ssh/id_rsa\n".b }
    let(:source) { double('source', reference: '/etc/passwd;rm -rf.png', source_type: 'foto', file: file) } # rubocop:disable RSpec/VerifiedDoubles

    after { FileUtils.remove_entry(pasta) }

    # O falso imprime o hOCR de "Pastel" (`saida` 'hocr') ou roda o comando dado.
    def tesseract_falso(saida)
      File.write(File.join(pasta, 'pastel.hocr'), hocr_de('Pastel'))
      saida = "cat #{pasta}/pastel.hocr" if saida == 'hocr'
      caminho = File.join(pasta, 'tesseract')
      File.write(caminho, "#!/bin/sh\nprintf '%s\\n' \"$@\" > #{pasta}/argv\n#{saida}\n")
      File.chmod(0o755, caminho)
    end

    def ler_com_o_falso
      with_modified_env(PATH: "#{pasta}:/usr/bin:/bin") { processor.extract }
    end

    it 'passes only the temporary .png to tesseract and removes it afterwards' do
      tesseract_falso('hocr')

      expect(ler_com_o_falso).to eq('Pastel')

      argv = File.readlines(File.join(pasta, 'argv'), chomp: true)
      expect(argv.size).to eq(5)
      expect(argv.first).to start_with(Dir.tmpdir).and end_with('.png')
      expect(argv.drop(1)).to eq(%w[stdout -l por hocr])
      expect(argv.join).not_to include('passwd', 'ssh', 'rm -rf')
      expect(File).not_to exist(argv.first)
    end

    it 'removes the temporary file when tesseract fails' do
      tesseract_falso('exit 1')

      expect { ler_com_o_falso }.to raise_error(described_class::ExtractionError, 'foto_ocr_failed')
      expect(File).not_to exist(File.readlines(File.join(pasta, 'argv'), chomp: true).first)
    end
  end
end
