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

    it 'na ligação que a agente de IA atendeu (caixa WAHA), usa as falas da ligação e não transcreve o áudio de novo' do
      inbox = create(:inbox, account: account, channel: create(:channel_api, account: account))
      da_caixa = create(:conversation, account: account, inbox: inbox)
      ligacao_da_ia = create(:call, account: account, inbox: inbox, conversation: da_caixa, contact: da_caixa.contact, provider: :waha,
                                    provider_call_id: 'C9', status: 'completed', meta: { 'gravacao' => { 'estado' => 'pronta' } })
      ligacao_da_ia.recording.attach(io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'ligacao.ogg', content_type: 'audio/ogg')
      ligacao_da_ia.merge_meta!('falas_ao_vivo' => [{ 'lado' => 'agente', 'texto' => 'Oi! Aqui é a Bia.', 't' => 1 },
                                                    { 'lado' => 'cliente', 'texto' => 'Quero visitar o apartamento.', 't' => 6 }])
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments)
      allow(ia).to receive(:create).and_return(text: { quis: 'Visitar o apartamento.', combinado: '' }.to_json)

      described_class.new(ligacao_da_ia).perform

      ligacao_da_ia.reload
      expect(transcricao).not_to have_received(:transcribe_segments)
      expect(ligacao_da_ia.meta['falas'].pluck('lado', 't')).to eq([['atendente', 1], ['cliente', 6]])
      expect(ligacao_da_ia.transcript).to eq("Atendente: Oi! Aqui é a Bia.\nCliente: Quero visitar o apartamento.")
      expect(ligacao_da_ia.meta['resumo']).to include('estado' => 'pronto', 'quis' => 'Visitar o apartamento.')
    end

    it 'sem fala nos dois lados: "não deu", sem gastar o resumo' do
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments).and_return(trechos([0, 'Tchau', 0.95]))
      allow(ia).to receive(:create)

      described_class.new(call).perform

      expect(described_class.estado(call.reload)).to eq('nao_deu')
      expect(ia).not_to have_received(:create)
    end

    it 'a nova tentativa usa as falas já transcritas: só refaz o resumo, sem pagar a transcrição de novo' do
      chave_da_conta
      call.merge_meta!('falas' => [{ 't' => 0, 'lado' => 'cliente', 'texto' => 'Quero mudar o plano.' }])
      allow(transcricao).to receive(:transcribe_segments)
      allow(ia).to receive(:create).and_return(text: { quis: 'Mudar o plano.', combinado: '' }.to_json)

      described_class.new(call).perform

      expect(transcricao).not_to have_received(:transcribe_segments)
      expect(call.reload.meta['resumo']).to include('estado' => 'pronto', 'quis' => 'Mudar o plano.')
    end

    it 'a resposta vazia da IA levanta o erro de leitura, com as falas já guardadas' do
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments).and_return(trechos([0, 'Quero mudar o plano.']))
      allow(ia).to receive(:create).and_return(text: '')

      expect { described_class.new(call).perform }.to raise_error(JSON::ParserError)
      expect(call.reload.meta['falas']).to be_present
    end

    it 'a resposta sem o objeto do resumo também é erro de leitura' do
      chave_da_conta
      allow(transcricao).to receive(:transcribe_segments).and_return(trechos([0, 'Oi']))
      allow(ia).to receive(:create).and_return(text: '"recusado"')

      expect { described_class.new(call).perform }.to raise_error(TypeError)
    end

    it 'sem o arquivo da gravação: "não deu"' do
      chave_da_conta
      call.recording.purge

      expect { described_class.new(call).perform }.to raise_error(described_class::Parou) { |erro| expect(erro.estado).to eq('nao_deu') }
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

  describe '.feito_ou_fazendo?' do
    it 'pronto, ou fazendo há pouco; o "fazendo" preso há mais que a trava pode ser pedido de novo' do
      call.update!(meta: { 'resumo' => { 'estado' => 'pronto' } })
      expect(described_class.feito_ou_fazendo?(call)).to be(true)

      call.update!(meta: { 'resumo' => { 'estado' => 'fazendo', 'em' => Time.current.to_i } })
      expect(described_class.feito_ou_fazendo?(call)).to be(true)

      call.update!(meta: { 'resumo' => { 'estado' => 'fazendo', 'em' => 1.hour.ago.to_i } })
      expect(described_class.feito_ou_fazendo?(call)).to be(false)

      call.update!(meta: { 'resumo' => { 'estado' => 'sem_credito', 'em' => Time.current.to_i } })
      expect(described_class.feito_ou_fazendo?(call)).to be(false)
    end
  end

  describe '.visivel' do
    def visivel(estado, quando)
      call.update!(meta: { 'resumo' => { 'estado' => estado, 'em' => quando.to_i } })
      described_class.visivel(Call.find(call.id))['estado']
    end

    it 'sem chave ativa agora, é "sem chave", qualquer que tenha sido o problema' do
      expect(visivel('chave_invalida', Time.current)).to eq('sem_chave')
    end

    it 'o problema anterior à última troca da chave vira "sem resumo"; o de depois continua' do
      hook = travel_to(1.hour.ago) { chave_da_conta }

      expect(visivel('sem_credito', 2.hours.ago)).to eq('sem_resumo')
      expect(visivel('sem_chave', 2.hours.ago)).to eq('sem_resumo')
      expect(visivel('sem_credito', Time.current)).to eq('sem_credito')

      hook.update!(status: 'disabled')
      expect(visivel('sem_credito', Time.current)).to eq('sem_chave')
    end

    it 'os outros estados passam como estão' do
      expect(visivel('pronto', Time.current)).to eq('pronto')
    end

    # #3565: nenhuma promessa eterna.
    it 'o "fazendo" preso há mais que a trava aparece como "não deu", com o "Tentar de novo"' do
      expect(visivel('fazendo', 5.minutes.ago)).to eq('fazendo')
      expect(visivel('fazendo', 1.hour.ago)).to eq('nao_deu')
    end

    it 'gravação guardada há mais que a trava e o resumo que nunca começou: "não deu"' do
      call.update!(meta: { 'gravacao' => { 'estado' => 'pronta', 'guardada_em' => 1.hour.ago.to_i } })
      expect(described_class.visivel(Call.find(call.id))).to include('estado' => 'nao_deu')

      call.update!(meta: { 'gravacao' => { 'estado' => 'pronta', 'guardada_em' => 1.minute.ago.to_i } })
      expect(described_class.visivel(Call.find(call.id))).to be_nil

      call.update!(meta: { 'gravacao' => { 'estado' => 'pronta' } })
      expect(described_class.visivel(Call.find(call.id))).to be_nil
    end
  end
end
