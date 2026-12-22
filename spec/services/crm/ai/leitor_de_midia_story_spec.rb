require 'rails_helper'

# #4011: a IA do CRM descreve a foto da menção num story pelo link, na chegada, sem guardar a mídia.
RSpec.describe Crm::Ai::LeitorDeMidia do
  let(:account) { create(:account) }
  let(:inbox) { create_crm_inbox(account: account) }
  let(:conversation) { create_crm_conversation(account: account, inbox: inbox, contact: create(:contact, account: account)) }
  let(:mensagem) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming) }
  let(:link) { 'https://www.example.com/story?signature=segredo-do-link' }
  let(:foto) { Rails.root.join('spec/assets/avatar.png').binread }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient, create: { text: 'uma sacola da loja' }) }
  let!(:mencao) { mensagem.attachments.create!(account: account, file_type: :story_mention, external_url: link) }

  before do
    limpar_redis_do_leitor
    account.enable_features!(described_class::FLAG)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(Rails.logger).to receive(:warn)
  end

  def meta
    mencao.reload.meta.to_h
  end

  it 'descreve a foto pelo link e não guarda a mídia', :aggregate_failures do
    stub_request(:get, link).to_return(status: 200, body: foto, headers: { 'Content-Type' => 'image/png' })

    expect(described_class.new(mensagem.reload).perform).to eq(1)

    expect(meta['ai_caption']).to eq('uma sacola da loja')
    enviada = "data:image/png;base64,#{Base64.strict_encode64(foto)}"
    expect(cliente).to have_received(:create)
      .with(hash_including(input: [hash_including(content: include(hash_including(image_url: enviada)))]))
    expect(mencao.file).not_to be_attached
    expect(Crm::Ai::TextoDaMidia.lido(mencao)).to eq('[story em que marcou a conta]: uma sacola da loja')
  end

  it 'no eco do story da conta, o texto diz que foi a conta que marcou o cliente' do
    mensagem.update!(message_type: :outgoing)
    mencao.update!(meta: { 'ai_caption' => 'uma sacola da loja' })

    expect(Crm::Ai::TextoDaMidia.fragmento(mencao.reload)).to eq('[story da conta em que marcou o cliente]: uma sacola da loja')
  end

  # A conta sem a flag do leitor descreve a foto na avaliação do card (Crm::Ai::MediaEnricher).
  describe 'sem a flag do leitor' do
    let(:card) do
      pipeline = create_crm_pipeline(account: account, user: create(:user, account: account, role: :administrator)).first
      account.crm_cards.create!(pipeline: pipeline, stage: pipeline.stages.first, title: 'Card', contact: conversation.contact,
                                primary_conversation: conversation, currency: 'BRL')
    end

    before do
      account.disable_features!(described_class::FLAG)
      allow(Crm::Ai::Config).to receive(:media_enabled?).and_return(true)
    end

    def avaliar
      Crm::Ai::MediaEnricher.new(card: card.reload).perform
    end

    it 'descreve a foto pelo link, uma vez só', :aggregate_failures do
      stub_request(:get, link).to_return(status: 200, body: foto, headers: { 'Content-Type' => 'image/png' })

      expect(avaliar).to eq(1)

      expect(Crm::Ai::TextoDaMidia.fragmento(mencao.reload)).to eq('[story em que marcou a conta]: uma sacola da loja')
      expect(mencao.file).not_to be_attached
      expect(avaliar).to eq(0)
      expect(cliente).to have_received(:create).once
    end

    it 'story fora do ar: não tenta de novo', :aggregate_failures do
      stub_request(:get, link).to_return(status: 404)

      avaliar

      expect(meta).to include('crm_ai_image_done' => true)
      expect(avaliar).to eq(0)
    end

    it 'Meta fora do ar: a próxima avaliação descreve', :aggregate_failures do
      stub_request(:get, link).to_return({ status: 503 }, { status: 200, body: foto, headers: { 'Content-Type' => 'image/png' } })

      avaliar
      expect(meta).not_to include('crm_ai_image_done')

      avaliar
      expect(meta['ai_caption']).to eq('uma sacola da loja')
    end

    it 'Meta fora do ar depois das 24 horas do story: não tenta de novo', :aggregate_failures do
      mencao.message.update!(created_at: 25.hours.ago)
      stub_request(:get, link).to_return(status: 503)

      avaliar

      expect(meta).to include('crm_ai_image_done' => true)
      expect(avaliar).to eq(0)
    end

    it 'não apaga a fala que o agente guardou durante a leitura', :aggregate_failures do
      stub_request(:get, link).to_return do
        Attachment.find(mencao.id).update!(meta: { 'transcribed_text' => 'olha que lindo' })
        { status: 200, body: 'bytes', headers: { 'Content-Type' => 'video/mp4' } }
      end

      avaliar

      expect(meta).to include('transcribed_text' => 'olha que lindo', 'crm_ai_image_done' => true)
    end
  end

  it 'story fora do ar: marca sem texto e não tenta de novo', :aggregate_failures do
    stub_request(:get, link).to_return(status: 404)

    described_class.new(mensagem.reload).perform

    expect(meta).to include('crm_ai_image_done' => true, Crm::Ai::FalhaDaMidia::FALHA => 'sem_texto')
    expect(described_class.pendente?(mencao, releitura: :mensagem_nova)).to be(false)
    expect(Crm::Ai::TextoDaMidia.fragmento(mencao)).to eq('[story em que marcou a conta]')
    expect(cliente).not_to have_received(:create)
    expect(Rails.logger).not_to have_received(:warn).with(include('segredo-do-link'))
  end

  it 'vídeo: marca sem texto, sem chamar a IA', :aggregate_failures do
    stub_request(:get, link).to_return(status: 200, body: 'bytes', headers: { 'Content-Type' => 'video/mp4' })

    described_class.new(mensagem.reload).perform

    expect(meta).to include(Crm::Ai::FalhaDaMidia::FALHA => 'sem_texto')
    expect(cliente).not_to have_received(:create)
  end

  it 'Meta fora do ar: fica pendente para o job tentar de novo', :aggregate_failures do
    stub_request(:get, link).to_return(status: 503)

    expect { described_class.new(mensagem.reload).perform }.to raise_error(ActiveStorage::FileNotFoundError)

    expect(described_class.pendente?(mencao.reload)).to be(true)
    expect(Attachment.where(id: mencao.id).merge(described_class.midia_para_reler)).to exist
  end
end
