require 'rails_helper'

describe Waha::Ligacoes::Gravacao do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:linha) do
    create(:message, message_type: :activity, inbox: inbox, account: account, conversation: conversation, content: 'Ligação de voz recebida')
  end
  let!(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'completed', message: linha)
  end
  let(:audio) { Rails.root.join('spec/assets/sample.ogg').binread }
  let(:sha) { Digest::SHA256.hexdigest(audio) }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, confirmar_gravacao: nil) }

  before do
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(motor).to receive(:gravacao) do |_call_id, destino|
      destino.write(audio)
      sha
    end
    allow(ActionCable.server).to receive(:broadcast)
  end

  def processar(extra = {})
    described_class.new(inbox: inbox, evento: { 'id' => 'C1', 'sha256' => sha, 'durationSeconds' => 192 }.merge(extra)).perform
  end

  def gravacao
    call.reload.meta['gravacao']
  end

  it 'guarda o áudio na linha da ligação, confirma ao motor e pede o resumo' do
    pede_o_resumo = have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)
    expect { processar }.to pede_o_resumo.and(not_have_enqueued_job(Messages::AudioTranscriptionJob))

    anexo = linha.reload.attachments.sole
    expect(anexo).to have_attributes(file_type: 'audio')
    expect(anexo.meta).to include('gravacao_da_ligacao' => true)
    expect(anexo.file.blob).to have_attributes(content_type: 'audio/mpeg')
    expect(gravacao).to include('estado' => 'pronta', 'sha256' => sha, 'atrasada' => false)
    expect(motor).to have_received(:confirmar_gravacao).with('C1', sha)
    expect(call.reload.recording_url).to be_present
  end

  it 'guarda em MP3 estéreo, o arquivo que abre em qualquer aparelho; o sha256 confirmado é o do arquivo do motor' do
    processar

    arquivo = linha.reload.attachments.sole.file
    expect(arquivo.filename.to_s).to end_with('.mp3')
    expect(arquivo.download.first(3)).to eq('ID3')
    canais = arquivo.open { |mp3| Open3.capture3('ffprobe', '-v', 'error', '-show_entries', 'stream=channels', '-of', 'csv=p=0', mp3.path).first }
    expect(canais.strip).to eq('2')
    expect(arquivo.blob.checksum).not_to eq(Digest::MD5.base64digest(audio))
    expect(motor).to have_received(:confirmar_gravacao).with('C1', sha)
  end

  it 'a parcial diz até onde gravou' do
    processar('partial' => true, 'durationSeconds' => 340)

    expect(gravacao).to include('estado' => 'parcial', 'parou_em' => 340)
  end

  it 'sha256 diferente do anunciado: nada guardado, nada confirmado, o job tenta de novo' do
    expect { processar('sha256' => 'f' * 64) }.to raise_error(described_class::ShaDiferente)

    expect(linha.reload.attachments).to be_empty
    expect(motor).not_to have_received(:confirmar_gravacao)
  end

  it 'o lembrete do que já está guardado só confirma de novo' do
    processar
    processar

    expect(motor).to have_received(:gravacao).once
    expect(motor).to have_received(:confirmar_gravacao).with('C1', sha).twice
    expect(linha.reload.attachments.count).to eq(1)
  end

  it 'outro job da mesma ligação em andamento: sai sem baixar' do
    Redis::Alfred.set("waha:ligacao:gravacao:#{call.id}", 1, ex: 60)

    processar

    expect(motor).not_to have_received(:gravacao)
  ensure
    Redis::Alfred.delete("waha:ligacao:gravacao:#{call.id}")
  end

  it 'sem a linha na conversa, a gravação fica no registro da ligação' do
    call.update!(message: nil)
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:achar).and_return(nil)

    processar

    expect(call.reload.recording).to be_attached
    expect(call.recording_url).to be_present
  end

  it 'a ligação que não foi gravada aparece assim na conversa' do
    processar('status' => 'skipped', 'sha256' => nil)

    expect(gravacao).to include('estado' => 'nao_gravada', 'equipe_avisada' => false)
    expect(motor).not_to have_received(:gravacao)
  end

  it 'disco cheio no motor: avisa a equipe e a conversa diz que ela já sabe' do
    with_modified_env(WAHA_CALLS_ALERT_EMAIL: 'equipe@example.com') do
      expect { processar('status' => 'skipped', 'sha256' => nil, 'reason' => 'disk_full') }
        .to have_enqueued_mail(Waha::Ligacoes::AvisoDaEquipeMailer, :problema)
    end

    expect(gravacao).to include('estado' => 'nao_gravada', 'equipe_avisada' => true)
  end

  it 'atrasada (overdue) e o motor fora do ar: a conversa mostra "a caminho" atrasada' do
    allow(motor).to receive(:gravacao).and_raise(Waha::Client::Error, 'fora do ar')

    expect { processar('overdue' => true) }.to raise_error(Waha::Client::Error)

    expect(gravacao).to include('estado' => 'a_caminho', 'atrasada' => true)
  end

  it 'evento de ligação que o painel não conhece não faz nada' do
    expect(described_class.new(inbox: inbox, evento: { 'id' => 'OUTRA' }).perform).to be_nil
    expect(motor).not_to have_received(:gravacao)
  end

  # Revisão do PR #3525.
  it 'o DELETE ao motor que falhou uma vez: o lembrete seguinte ainda pede o resumo' do
    allow(motor).to receive(:confirmar_gravacao).and_raise(Waha::Client::Error, 'fora do ar')
    expect { processar }.to raise_error(Waha::Client::Error)
    allow(motor).to receive(:confirmar_gravacao).and_return(nil)

    expect { processar }.to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)
    expect(motor).to have_received(:gravacao).once
  end

  it 'o lembrete da ligação que já tem resumo não pede outro' do
    processar
    call.reload.merge_meta!('resumo' => { 'estado' => 'pronto', 'em' => Time.current.to_i })

    expect { processar }.not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
  end

  it 'o job que repete depois de anexar não cria um segundo áudio na linha' do
    linha.attachments.create!(account_id: account.id, file_type: :audio, meta: { 'gravacao_da_ligacao' => true },
                              file: { io: StringIO.new(audio), filename: 'ligacao.ogg', content_type: 'audio/ogg' })

    processar

    expect(linha.reload.attachments.count).to eq(1)
    expect(gravacao).to include('estado' => 'pronta')
  end

  # #3565: o arquivo sobe antes do anexo existir, e nada se confirma ao motor sem ele no armazenamento.
  def no_armazenamento?(anexo)
    anexo.file.blob.service.exist?(anexo.file.blob.key)
  end

  it 'o callback do anexo que levanta erro não perde o arquivo; a repetição confirma sem criar outro áudio' do
    allow_any_instance_of(Attachment).to receive(:broadcast_message_update_for_audio).and_raise('callback quebrado') # rubocop:disable RSpec/AnyInstance

    expect { processar }.to raise_error(RuntimeError, 'callback quebrado')
    expect(no_armazenamento?(linha.reload.attachments.sole)).to be(true)
    expect(motor).not_to have_received(:confirmar_gravacao)

    allow_any_instance_of(Attachment).to receive(:broadcast_message_update_for_audio).and_call_original # rubocop:disable RSpec/AnyInstance
    processar

    expect(linha.reload.attachments.count).to eq(1)
    expect(gravacao).to include('estado' => 'pronta', 'sha256' => sha)
    expect(motor).to have_received(:confirmar_gravacao).with('C1', sha).once
  end

  it 'a gravação pronta cujo arquivo não está no armazenamento: o lembrete baixa de novo e sobe antes de confirmar' do
    processar
    blob = linha.reload.attachments.sole.file.blob
    blob.service.delete(blob.key)
    allow(motor).to receive(:confirmar_gravacao) { expect(no_armazenamento?(linha.reload.attachments.sole)).to be(true) }

    processar

    expect(motor).to have_received(:gravacao).twice
    expect(motor).to have_received(:confirmar_gravacao).with('C1', sha).twice
    expect(linha.reload.attachments.sole.file.blob.content_type).to eq('audio/mpeg')
    expect(gravacao).to include('estado' => 'pronta')
  end

  it 'a conversão para MP3 que falhou: nada guardado, nada confirmado, o job tenta de novo' do
    allow(Open3).to receive(:capture3).and_return(['', 'erro do ffmpeg', instance_double(Process::Status, success?: false)])

    expect { processar }.to raise_error(described_class::ConversaoFalhou)

    expect(linha.reload.attachments).to be_empty
    expect(described_class.estado(call.reload)).to be_nil
    expect(motor).not_to have_received(:confirmar_gravacao)
  end

  it 'marca quando guardou (o resumo que nunca começou não fica prometido para sempre)' do
    freeze_time do
      processar

      expect(gravacao).to include('guardada_em' => Time.current.to_i)
    end
  end

  describe '.marcar!' do
    it 'o aviso atrasado do fim não apaga a gravação guardada nem a volta para "a caminho"' do
      antiga = Call.find(call.id)
      processar

      described_class.marcar!(antiga, estado: 'a_caminho', atrasada: true)

      expect(gravacao).to include('estado' => 'pronta', 'sha256' => sha)
      expect(gravacao).not_to include('atrasada' => true)
    end

    it 'junta ao que está gravado agora, não ao que estava na memória' do
      antiga = Call.find(call.id)
      described_class.marcar!(Call.find(call.id), estado: 'a_caminho')

      described_class.marcar!(antiga, equipe_avisada: true)

      expect(gravacao).to include('estado' => 'a_caminho', 'equipe_avisada' => true)
    end
  end
end
