require 'rails_helper'

describe Waha::Ligacoes::Resumo do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:call) do
    create(:call, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'completed',
                  meta: { 'gravacao' => { 'estado' => 'pronta' } })
  end
  let(:transcricao) { instance_double(Crm::Ai::TranscriptionClient) }
  let(:ia) { instance_double(Crm::Ai::ResponsesClient) }
  let(:ffmpeg_ok) { instance_double(Process::Status, success?: true) }

  def chave_da_conta(settings = { 'api_key' => 'sk-da-conta' })
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: settings)
  end

  def trechos(*lista)
    { 'segments' => lista.map { |inicio, texto, silencio = 0.1| { 'start' => inicio, 'text' => texto, 'no_speech_prob' => silencio } } }
  end

  before do
    call.recording.attach(io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'ligacao.ogg', content_type: 'audio/ogg')
    allow(Open3).to receive(:capture3).and_return(['', '', ffmpeg_ok])
    allow(Crm::Ai::TranscriptionClient).to receive(:new).and_return(transcricao)
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(ia)
    allow(ActionCable.server).to receive(:broadcast)
  end

  describe '#perform' do
    it 'sem a chave da conta para, mesmo com a chave da plataforma configurada' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'sk-da-plataforma')

      expect { described_class.new(call).perform }.to raise_error(described_class::Parou) { |erro| expect(erro.estado).to eq('sem_chave') }
      expect(Crm::Ai::TranscriptionClient).not_to have_received(:new)
    end

    it 'transcreve cada lado à parte, junta as falas em ordem e resume' do
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments) do |caminho|
        if caminho.end_with?('cliente.ogg')
          trechos([0, 'Quero mudar o plano.'], [9, 'Obrigado'], [20, 'Legendas pela comunidade', 0.9])
        else
          trechos([4, 'Mando a proposta na sexta.'])
        end
      end
      allow(ia).to receive(:create).and_return(text: { quis: 'Mudar o plano.', combinado: 'Proposta na sexta.' }.to_json)

      described_class.new(call).perform

      call.reload
      expect(call.meta['falas'].pluck('lado', 't')).to eq([['cliente', 0], ['atendente', 4], ['cliente', 9]])
      expect(call.transcript).to eq("Cliente: Quero mudar o plano.\nAtendente: Mando a proposta na sexta.\nCliente: Obrigado")
      expect(call.meta['resumo']).to include('estado' => 'pronto', 'quis' => 'Mudar o plano.', 'combinado' => 'Proposta na sexta.')
      expect(Open3).to have_received(:capture3) { |*args| expect(args).to include('ffmpeg', 'pan=mono|c0=c0', 'pan=mono|c0=c1') }
      expect(Crm::Ai::TranscriptionClient).to have_received(:new).with(credential: hash_including(api_key: 'sk-da-conta', source: :hook))
    end

    it 'sem fala nos dois lados: "não deu", sem gastar o resumo' do
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments).and_return(trechos([0, 'Tchau', 0.95]))
      allow(ia).to receive(:create)

      described_class.new(call).perform

      expect(described_class.estado(call.reload)).to eq('nao_deu')
      expect(ia).not_to have_received(:create)
    end

    it 'o ffmpeg que não separa os lados vira "não deu"' do
      chave_da_conta
      allow(Open3).to receive(:capture3).and_return(['', 'Invalid data', instance_double(Process::Status, success?: false)])

      expect { described_class.new(call).perform }.to raise_error(described_class::Parou) { |erro| expect(erro.estado).to eq('nao_deu') }
    end
  end

  describe '.natureza' do
    def erro_da_ia(**opcoes)
      Crm::Ai::ResponsesClient::Error.new('falhou', **opcoes)
    end

    it 'separa o que só o administrador resolve do que tenta de novo sozinho' do
      expect(described_class.natureza(erro_da_ia(status: 429, code: 'insufficient_quota'))).to eq('sem_credito')
      expect(described_class.natureza(erro_da_ia(status: 401))).to eq('chave_invalida')
      expect(described_class.natureza(erro_da_ia(status: 503))).to eq('passageira')
      expect(described_class.natureza(erro_da_ia(status: 400))).to eq('nao_deu')
    end

    it 'lê também os erros da transcrição (Faraday)' do
      sem_credito = Faraday::ClientError.new('quota', { status: 429, body: { error: { code: 'insufficient_quota' } }.to_json })
      recusada = Faraday::UnauthorizedError.new('401', { status: 401, body: '' })

      expect(described_class.natureza(sem_credito)).to eq('sem_credito')
      expect(described_class.natureza(recusada)).to eq('chave_invalida')
    end
  end
end
