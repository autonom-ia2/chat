require 'rails_helper'

# PDF anexado na conversa (#319). O caso que motiva isto é a RENOVAÇÃO: o cliente manda a apólice e
# o agente para de interrogar. Medido em 04/09/2026 numa apólice de auto real (HDI, 4 páginas): a
# extração de texto recuperou classe de bônus, sinistros, seguradora anterior e a tabela de
# coberturas com franquia — por isso o caminho é TEXTO, não `input_file`.
RSpec.describe Autonomia::Agents::Operate::MessageMedia do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom',
                                     status: :active, enabled: true, instruction: 'Atenda.')
  end
  let(:processor) { Autonomia::Agents::Knowledge::Processors::Pdf }
  let(:avisos) { Autonomia::Agents::Operate::FormatosDaConversa::AVISOS }

  def message_with(file_type:, path: Rails.root.join('spec/assets/sample.pdf'), content_type: 'application/pdf')
    message = create(:message, account: account, conversation: conversation, inbox: inbox)
    attachment = message.attachments.new(account_id: account.id, file_type: file_type)
    attachment.file.attach(io: File.open(path), filename: File.basename(path), content_type: content_type)
    attachment.save!
    message
  end

  def extract_for(message)
    described_class.new(messages: [message], agent: agent).extract
  end

  it 'turns an attached PDF into text the agent can read' do
    # Arrange
    message = message_with(file_type: :file)

    # Act
    result = extract_for(message)

    # Assert
    expect(result.documents.size).to eq(1)
    expect(result.documents.first[:name]).to eq('sample.pdf')
    expect(result.documents.first[:text]).to be_present
    # a identidade do conteúdo viaja com o texto: é por ela que o especialista sabe o que já entrou
    expect(result.documents.first[:checksum]).to eq(message.attachments.first.file.blob.checksum)
  end

  it 'leaves images and audio alone — a PDF is a third channel, not a replacement' do
    # Arrange
    message = message_with(file_type: :file)

    # Act
    result = extract_for(message)

    # Assert
    expect(result.images).to be_empty
    expect(result.transcripts).to be_empty
    expect(result).not_to be_empty
  end

  it 'sends a photo sent "as a document" to the image reader, not to the document one (#3991)', :aggregate_failures do
    # Arrange — o WhatsApp entrega a foto mandada como documento com `file_type: file`; quem decide é o formato do blob
    message = message_with(file_type: :file, path: Rails.root.join('spec/assets/sample.png'), content_type: 'image/png')

    # Act
    result = extract_for(message)

    # Assert
    expect(result.documents).to eq([])
    expect(result.images.sole).to start_with('data:image/png;base64,')
  end

  it 'refuses an oversized PDF before downloading the blob, and says so to the agent' do
    # Arrange
    stub_const('Autonomia::Agents::Config::MAX_DOCUMENT_BYTES', 1)
    message = message_with(file_type: :file)

    # Act / Assert — o processor nem chega a ser construído
    expect(processor).not_to receive(:new)
    expect(extract_for(message).documents.sole).to include(aviso: true, text: avisos[:grande])
  end

  it 'keeps the turn alive when the PDF cannot be read' do
    # Arrange — PDF corrompido é o caso comum; o agente segue e pergunta os dados na conversa
    message = message_with(file_type: :file)
    quebrado = instance_double(processor)
    allow(quebrado).to receive(:extract).and_raise(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'pdf_parse_failed')
    allow(processor).to receive(:new).and_return(quebrado)

    # Act
    result = extract_for(message)

    # Assert — sem o erro técnico: o aviso diz o caminho
    expect(result.documents.sole).to include(name: 'sample.pdf', aviso: true, text: avisos[:nao_abriu])
    expect(result.documents.sole[:text]).not_to include('pdf_parse_failed')
  end

  it 'does not blame the file for an error of ours (#3991)' do
    # Arrange — um erro do código ou do storage não é "arquivo com senha ou corrompido"
    message = message_with(file_type: :file)
    allow(processor).to receive(:new).and_raise(NoMethodError)

    # Act / Assert
    expect(extract_for(message).documents.sole).to include(aviso: true, text: avisos[:nao_leu_agora])
  end

  it 'normalises the text, because a decomposed accent breaks every field search' do
    # Arrange — na apólice real o "ô" de bônus veio como o + acento combinante, e procurar por
    # "bônus" não casava. Sem NFC, a extração parece ter perdido o campo que ela recuperou.
    decomposto = 'Classe de Bônus : 09'.unicode_normalize(:nfd)
    allow(processor).to receive(:new).and_return(instance_double(processor, extract: decomposto))
    message = message_with(file_type: :file)

    # Act
    text = extract_for(message).documents.first[:text]

    # Assert
    expect(text).to eq('Classe de Bônus : 09')
    expect(text).not_to eq(decomposto)
  end

  # O OCR não tem teto de custo: rasteriza página por página a 300 DPI. Num turno com cliente
  # esperando e 120s de limite, um escaneado de poucos MB trava o atendimento. A base de
  # conhecimento continua com OCR — lá roda em job e ninguém espera.
  it 'never runs OCR in a live conversation' do
    # Arrange
    espiao = instance_double(processor, extract: 'texto')
    allow(processor).to receive(:new).and_return(espiao)
    message = message_with(file_type: :file)

    # Act
    extract_for(message)

    # Assert
    expect(processor).to have_received(:new).with(anything, ocr: false)
  end

  it 'gives up on a scanned PDF instead of holding the turn, and the agent asks for a photo' do
    # Arrange — sem camada de texto e sem OCR, a extração volta vazia. O agente pede uma foto, que ele vê.
    allow(processor).to receive(:new).and_return(instance_double(processor, extract: '   '))
    message = message_with(file_type: :file)

    # Act / Assert
    expect(extract_for(message).documents.sole).to include(aviso: true, text: avisos[:sem_texto])
  end

  # ENTREGA 1: o especialista lê os PDFs das mensagens anteriores por `documents`, e só por eles —
  # sem transcrever áudio (custo por chamada) nem baixar imagem. `extract` continua fazendo os três.
  it 'documents reads PDFs only: no audio transcription, no image download' do
    # Arrange — um PDF, um áudio e uma imagem na mesma mensagem
    message = message_with(file_type: :file)
    audio = message.attachments.new(account_id: account.id, file_type: :audio)
    audio.file.attach(io: StringIO.new('ogg'), filename: 'voz.ogg', content_type: 'audio/ogg')
    audio.save!
    imagem = message.attachments.new(account_id: account.id, file_type: :image)
    imagem.file.attach(io: StringIO.new('png'), filename: 'foto.png', content_type: 'image/png')
    imagem.save!
    # Com credencial disponível, o caminho de áudio TRANSCREVERIA; a guarda é que ele nem é tentado.
    resolver = instance_double(Crm::Ai::CredentialResolver, resolve: 'ai-credential')
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolver)
    transcritor = instance_double(Crm::Ai::TranscriptionClient, transcribe: 'texto do áudio')
    allow(Crm::Ai::TranscriptionClient).to receive(:new).and_return(transcritor)

    # Act
    docs = described_class.new(messages: [message], agent: agent).documents

    # Assert
    expect(docs.map { |doc| doc[:name] }).to eq(['sample.pdf'])
    expect(Crm::Ai::TranscriptionClient).not_to have_received(:new)
    expect(Crm::Ai::CredentialResolver).not_to have_received(:new)
  end

  it 'caps how many documents one turn reads, and the one left out is not silent', :aggregate_failures do
    # Arrange
    message = create(:message, account: account, conversation: conversation, inbox: inbox)
    (Autonomia::Agents::Config::MAX_DOCUMENTS_PER_MESSAGE + 1).times do
      attachment = message.attachments.new(account_id: account.id, file_type: :file)
      attachment.file.attach(io: File.open(Rails.root.join('spec/assets/sample.pdf')),
                             filename: 'apolice.pdf', content_type: 'application/pdf')
      attachment.save!
    end
    allow(processor).to receive(:new).and_call_original

    # Act
    docs = extract_for(message).documents

    # Assert — o terceiro nem é baixado
    expect(docs.count { |doc| !doc[:aviso] }).to eq(Autonomia::Agents::Config::MAX_DOCUMENTS_PER_MESSAGE)
    expect(docs.last).to include(aviso: true, text: avisos[:alem_do_teto])
    expect(processor).to have_received(:new).exactly(Autonomia::Agents::Config::MAX_DOCUMENTS_PER_MESSAGE).times
  end
end
