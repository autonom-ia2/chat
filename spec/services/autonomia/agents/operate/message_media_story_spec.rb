require 'rails_helper'

# #4011: a menção num story tem só o link da Meta. O turno do agente a abre na hora e a recebe como recebia quando havia a cópia: a
# foto como imagem, o vídeo pela fala. Nada fica guardado, e o link nunca vai ao log.
RSpec.describe Autonomia::Agents::Operate::MessageMedia do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom', status: :active, enabled: true, instruction: 'Atenda.')
  end
  let(:mensagem) { create(:message, account: account, conversation: conversation, inbox: inbox) }
  let(:link) { 'https://www.example.com/story?signature=segredo-do-link' }
  let(:foto) { Rails.root.join('spec/assets/avatar.png').binread }
  let(:avisos) { Autonomia::Agents::Operate::FormatosDaConversa::AVISOS }
  let(:temporarios) { [] }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    allow(Rails.logger).to receive(:warn)
    allow(Tempfile).to receive(:new).and_wrap_original do |original, *args, **opcoes|
      original.call(*args, **opcoes).tap { |arquivo| temporarios << arquivo }
    end
  end

  def mencao(url = link)
    mensagem.attachments.create!(account: account, file_type: :story_mention, external_url: url)
  end

  def responde(corpo, tipo, url = link)
    stub_request(:get, url).to_return(status: 200, body: corpo, headers: { 'Content-Type' => tipo })
  end

  def extrair(**)
    described_class.new(messages: [mensagem.reload], agent: agent).extract(**)
  end

  def expect_nada_guardado
    expect(ActiveStorage::Attachment.where(record_type: 'Attachment')).to be_empty
    expect(temporarios).to be_present.and(all(be_closed))
    expect(Rails.logger).not_to have_received(:warn).with(include('segredo-do-link'))
  end

  it 'a foto chega ao modelo, e nada fica guardado', :aggregate_failures do
    mencao
    responde(foto, 'image/png')

    resultado = extrair

    expect(resultado.images).to eq(["data:image/png;base64,#{Base64.strict_encode64(foto)}"])
    expect(resultado.documents).to eq([])
    expect_nada_guardado
  end

  it 'a foto num formato que o modelo não vê vira o aviso de sempre' do
    mencao
    responde('BM', 'image/bmp')

    expect(extrair.documents.sole).to include(aviso: true, text: avisos[:foto_formato])
  end

  it 'a menção que ainda tem arquivo é lida do arquivo, sem abrir o link', :aggregate_failures do
    antiga = mencao
    antiga.file.attach(io: StringIO.new(foto), filename: 'story.png', content_type: 'image/png')
    antiga.update!(file_type: :image)

    expect(extrair.images.size).to eq(1)
    expect(a_request(:get, link)).not_to have_been_made
  end

  it 'a resposta a story segue só com o texto', :aggregate_failures do
    mensagem.attachments.create!(account: account, file_type: :ig_story, external_url: link)

    expect(extrair).to have_attributes(images: [], documents: [])
    expect(a_request(:get, link)).not_to have_been_made
  end

  describe 'o vídeo' do
    let(:transcricoes) { instance_double(Crm::Ai::TranscriptionClient) }
    let(:recebidos) { [] }

    before do
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
      allow(Crm::Ai::TranscriptionClient).to receive(:new).and_return(transcricoes)
      allow(transcricoes).to receive(:transcribe) do |anexo|
        recebidos << [anexo.id, anexo.file.blob.filename.to_s, anexo.file.blob.open(&:read)]
        'olha que lindo ficou'
      end
      responde('bytes do video', 'video/mp4')
    end

    it 'a fala chega ao modelo e fica no anexo, sem o vídeo', :aggregate_failures do
      anexo = mencao

      expect(extrair.documents.sole).to include(name: 'story.mp4', text: include('olha que lindo ficou'))
      expect(recebidos).to eq([[anexo.id, 'story.mp4', 'bytes do video']])
      expect(anexo.reload.meta['transcribed_text']).to eq('olha que lindo ficou')
      expect_nada_guardado
    end

    it 'a fala já ouvida continua valendo depois que o link vence', :aggregate_failures do
      mencao
      extrair
      stub_request(:get, link).to_return(status: 404)

      expect(extrair.documents.sole).to include(name: 'story.mp4', text: include('olha que lindo ficou'))
      expect(transcricoes).to have_received(:transcribe).once
      expect_nada_guardado
    end

    it 'só conta como ouvido o vídeo cuja fala chegou ao modelo', :aggregate_failures do
      primeiro = mencao
      alem_do_teto = mencao
      alem_do_teto.update!(meta: { 'transcribed_text' => 'fala de um turno anterior' })
      leitor = described_class.new(messages: [mensagem.reload], agent: agent)

      leitor.extract

      expect(leitor.ouvidos).to eq([primeiro.id])
    end

    it 'na ligação (`videos: false`) o vídeo não é lido', :aggregate_failures do
      mencao

      expect(extrair(videos: false).documents).to eq([])
      expect(transcricoes).not_to have_received(:transcribe)
    end
  end

  describe 'quando o link não abre' do
    let!(:com_foto) do
      create(:message, account: account, conversation: conversation, inbox: inbox).tap do |outra|
        anexo = outra.attachments.new(account_id: account.id, file_type: :image)
        anexo.file.attach(io: StringIO.new(foto), filename: 'foto.png', content_type: 'image/png')
        anexo.save!
      end
    end

    # O outro anexo do turno continua lido.
    def expect_so_a_outra_foto
      mencao
      resultado = described_class.new(messages: [mensagem.reload, com_foto.reload], agent: agent).extract
      expect(resultado.images.size).to eq(1)
      expect(temporarios).to all(be_closed)
      expect(Rails.logger).not_to have_received(:warn).with(include('segredo-do-link'))
    end

    it 'story fora do ar', :aggregate_failures do
      stub_request(:get, link).to_return(status: 404)
      expect_so_a_outra_foto
      expect(Rails.logger).to have_received(:warn).with(include('motivo=http_404'))
    end

    it 'prazo vencido', :aggregate_failures do
      stub_request(:get, link).to_timeout
      expect_so_a_outra_foto
    end

    it 'grande demais', :aggregate_failures do
      stub_const('Autonomia::Agents::Operate::StoryPeloLink::MAX_BYTES', 10)
      responde(foto, 'image/png')
      expect_so_a_outra_foto
    end

    it 'página no lugar da mídia', :aggregate_failures do
      responde('<html></html>', 'text/html')
      expect_so_a_outra_foto
    end

    it 'erro inesperado', :aggregate_failures do
      allow(SafeFetch).to receive(:fetch).and_raise(ArgumentError)
      expect_so_a_outra_foto
    end
  end

  it 'além do teto de fotos do turno, a menção vira o aviso de sempre', :aggregate_failures do
    urls = Array.new(5) { |indice| "https://www.example.com/story-#{indice}" }
    urls.each do |url|
      mencao(url)
      responde(foto, 'image/png', url)
    end

    resultado = extrair

    expect(resultado.images.size).to eq(4)
    expect(resultado.documents.sole).to include(aviso: true, text: avisos[:foto_alem_do_teto])
  end
end
