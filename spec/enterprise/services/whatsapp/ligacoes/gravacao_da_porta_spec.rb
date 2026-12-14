require 'rails_helper'

# #3759 — a gravação da ligação da API oficial que a agente de voz atendeu pela porta, do arquivo ao cartão.
describe Whatsapp::Ligacoes::GravacaoDaPorta do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, validate_provider_config: false, sync_templates: false)
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:linha) { create(:message, account: account, inbox: inbox, conversation: conversation, content_type: 'voice_call') }
  let(:meta) { { 'agente_ia' => 7, 'agente_ia_nome' => 'Bia' } }
  let!(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :whatsapp, direction: :incoming,
                  status: 'completed', provider_call_id: 'wacid.1', message: linha, meta: meta)
  end
  let(:audio) { Rails.root.join('spec/assets/sample.ogg').binread }
  let(:sha) { Digest::SHA256.hexdigest(audio) }
  let(:base) { 'http://porta:8090/pernas/wacid.1/gravacao' }
  let!(:baixar) { stub_request(:get, base).to_return(status: 200, body: audio, headers: { 'X-C2Y-Recording-Sha256' => sha }) }
  let!(:confirmar) { stub_request(:delete, base).with(query: { sha256: sha }).to_return(status: 204) }

  around do |example|
    with_modified_env(PORTA_OFICIAL_URL: 'http://porta:8090', PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                      PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') { example.run }
  end

  after { Redis::Alfred.delete(Whatsapp::Ligacoes::SaudeDaPorta::CHAVE) }

  def processar(extra = {})
    evento = { 'id' => 'wacid.1', 'status' => 'ready', 'sha256' => sha, 'durationSeconds' => 42 }.merge(extra)
    described_class.new(call: call.reload, evento: evento).perform
  end

  def gravacao
    call.reload.meta['gravacao']
  end

  it 'guarda o áudio em estéreo na linha da ligação, confirma à porta e leva tudo para o cartão' do
    expect { processar }.not_to have_enqueued_job(Messages::AudioTranscriptionJob)

    anexo = linha.reload.attachments.sole
    expect(anexo).to have_attributes(file_type: 'audio', meta: include('gravacao_da_ligacao' => true))
    canais = anexo.file.open { |mp3| Open3.capture3('ffprobe', '-v', 'error', '-show_entries', 'stream=channels', '-of', 'csv=p=0', mp3.path).first }
    expect(canais.strip).to eq('2')
    expect(call.reload.push_event_data).to include(recording_url: be_present, gravacao: include('estado' => 'pronta', 'sha256' => sha))
    expect(confirmar).to have_been_requested
  end

  it 'pede o resumo quando as falas não o pediram, e só então' do
    expect { processar }.to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)

    call.reload.merge_meta!('resumo' => { 'estado' => 'pronto', 'em' => Time.current.to_i })
    expect { processar }.not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
    expect(linha.reload.attachments.count).to eq(1)
    expect(baixar).to have_been_requested.once
  end

  it 'a porta fora do ar no meio: a conversa diz que a gravação vem, nada é confirmado, e a porta segue atendendo' do
    stub_request(:get, base).to_timeout

    expect { processar }.to raise_error(Waha::Client::Timeout)

    expect(gravacao).to include('estado' => 'a_caminho')
    expect(confirmar).not_to have_been_requested
    expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(true)
  end

  it 'o arquivo que chegou diferente do anunciado não é guardado nem confirmado' do
    stub_request(:get, base).to_return(status: 200, body: 'outro', headers: { 'X-C2Y-Recording-Sha256' => sha })

    expect { processar }.to raise_error(Waha::Ligacoes::Gravacao::ShaDiferente)

    expect(linha.reload.attachments).to be_empty
    expect(confirmar).not_to have_been_requested
  end

  it 'a ligação que a porta não pôde gravar aparece assim, e o aviso sai da lista da porta' do
    lido = stub_request(:delete, base).to_return(status: 204)

    processar('status' => 'skipped', 'sha256' => nil, 'reason' => 'disk_full')

    expect(gravacao).to include('estado' => 'nao_gravada')
    expect(lido).to have_been_requested
    expect(baixar).not_to have_been_requested
  end

  # Nunca duas gravações na mesma ligação.
  describe 'a ligação que uma pessoa atendeu no painel' do
    let(:meta) { {} }

    it 'a cópia da porta é descartada, e a do navegador fica sozinha' do
      do_navegador = linha.attachments.create!(account_id: account.id, file_type: :audio,
                                               file: { io: StringIO.new(audio), filename: 'ligacao.webm', content_type: 'audio/webm' })
      call.update!(accepted_by_agent: create(:user, account: account))

      processar

      expect(linha.reload.attachments).to contain_exactly(do_navegador)
      expect(gravacao).to be_nil
      expect(baixar).not_to have_been_requested
      expect(confirmar).to have_been_requested
    end

    it 'ainda tocando, espera: a agente pode estar atendendo agora' do
      call.update!(status: 'ringing')

      processar

      expect(confirmar).not_to have_been_requested
    end
  end

  it 'a ligação da agente que já tem um áudio na linha não ganha outro' do
    linha.attachments.create!(account_id: account.id, file_type: :audio,
                              file: { io: StringIO.new(audio), filename: 'ligacao.webm', content_type: 'audio/webm' })

    processar

    expect(linha.reload.attachments.count).to eq(1)
    expect(confirmar).to have_been_requested
  end

  it 'com "Gravar as ligações" desligada na caixa, não guarda nada' do
    call.update!(recording_enabled: false)

    processar

    expect(linha.reload.attachments).to be_empty
    expect(confirmar).to have_been_requested
  end
end
