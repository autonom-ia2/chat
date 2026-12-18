require 'rails_helper'

# #3991 — o Word do edital, com a cara do PDF para a leitura: partes de ~uma página, sem página que o cliente veja.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::ArquivoDoWord do
  let(:account) { create(:account) }
  # Um canal de cliente (a API): o widget do site recusa o Word com o tipo genérico.
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:tipo) { described_class::TIPO }
  let(:paragrafo) { "Cláusula sobre a garantia contratual de cinco por cento do valor do contrato. #{'Texto. ' * 20}" }

  def word(*paragrafos)
    corpo = paragrafos.map { |texto| "<w:p><w:r><w:t>#{texto}</w:t></w:r></w:p>" }.join
    xml = '<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' \
          "<w:body>#{corpo}</w:body></w:document>"
    Zip::OutputStream.write_buffer do |saida|
      saida.put_next_entry('word/document.xml')
      saida.write(xml)
    end.string
  end

  def anexo(bytes, nome: 'edital.docx', tipo_do_anexo: tipo)
    mensagem = create(:message, account: account, inbox: inbox, conversation: create(:conversation, account: account, inbox: inbox))
    mensagem.attachments.new(account_id: account.id, file_type: :file).tap do |anexo|
      anexo.file.attach(io: StringIO.new(bytes), filename: nome, content_type: tipo_do_anexo, identify: false)
      anexo.save!
    end
  end

  it 'parte o texto entre parágrafos, em ~uma página cada, e não é escaneado', :aggregate_failures do
    arquivo = described_class.new(anexo(word(*[paragrafo] * 30)).file, 'edital.docx')

    expect(arquivo.paginas.size).to be > 1
    expect(arquivo.paginas).to all(satisfy { |parte| parte.length <= described_class::PAGINA })
    expect(arquivo.paginas.join("\n")).to include('cinco por cento')
    expect(arquivo).to have_attributes(nome: 'edital.docx', escaneado?: false, data_url: nil, sem_paginas?: true, incompleto?: false)
  end

  it 'o parágrafo gigante é cortado no teto da página do PDF, e a leitura sai incompleta', :aggregate_failures do
    stub_const('Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::MAX_DA_PAGINA', 300)

    arquivo = described_class.new(anexo(word(paragrafo * 3)).file, 'edital.docx')

    expect(arquivo.paginas.sole.length).to eq(300)
    expect(arquivo).to be_incompleto
  end

  it 'quebrado, sem texto ou grande demais: ilegível, como o PDF', :aggregate_failures do
    ilegivel = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::Ilegivel

    expect { described_class.new(anexo('não é um Word').file, 'x.docx') }.to raise_error(ilegivel, 'nao_abriu')
    expect { described_class.new(anexo(word('')).file, 'x.docx') }.to raise_error(ilegivel, 'sem_texto')

    stub_const('Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::MAX_BYTES', 10)
    expect { described_class.new(anexo(word(paragrafo)).file, 'x.docx') }.to raise_error(ilegivel, 'grande_demais')
  end

  it 'o Word que o leitor leu só em parte (o XML quebrou no meio) sai incompleto' do
    leitor = instance_double(Autonomia::Agents::Knowledge::Processors::Docx, extract: paragrafo, parcial?: true)
    allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new).and_return(leitor)

    expect(described_class.new(anexo(word(paragrafo)).file, 'edital.docx')).to be_incompleto
  end

  it 'o Word que passa do teto do leitor é grande demais, não quebrado' do
    leitor = instance_double(Autonomia::Agents::Knowledge::Processors::Docx)
    allow(leitor).to receive(:extract).and_raise(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'docx_too_large')
    allow(Autonomia::Agents::Knowledge::Processors::Docx).to receive(:new).and_return(leitor)

    expect { described_class.new(anexo(word(paragrafo)).file, 'x.docx') }
      .to raise_error(Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Arquivo::Ilegivel, 'grande_demais')
  end

  it 'reconhece o Word pelo tipo ou, no tipo genérico, pelo nome', :aggregate_failures do
    expect(described_class.do_tipo?(anexo(word(paragrafo)).file.blob)).to be(true)
    expect(described_class.do_tipo?(anexo('x', nome: 'contrato.docx', tipo_do_anexo: 'application/octet-stream').file.blob)).to be(true)
    expect(described_class.do_tipo?(anexo('x', nome: 'contrato.doc', tipo_do_anexo: 'application/msword').file.blob)).to be(false)
  end
end
