require 'rails_helper'

describe Waha::Ligacoes::Status do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  # O painel mostra o available_name (display_name primeiro); a factory sorteia um display_name.
  let(:agent) do
    create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com')
  end

  before do
    account.update!(locale: 'pt_BR')
    account.enable_features!('ligacoes_no_painel')
    allow(ActionCable.server).to receive(:broadcast)
  end

  # A linha como o conector a grava (Waha::RichNative::Inbound::Call): escrita interna, senão o ContractGuard tira o
  # waha_call_summary na criação.
  def linha(call_id = 'C1')
    mensagem = build(:message, message_type: :activity, inbox: inbox, account: account, conversation: conversation,
                               content: 'Ligação de voz recebida',
                               content_attributes: { 'waha_call_summary' => { 'call_id' => call_id, 'outcome' => 'ringing',
                                                                              'is_video' => false, 'at' => Time.current.iso8601 } })
    Waha::RichNative::InternalWrite.mark!(mensagem).save!
    mensagem
  end

  def evento(status, extra = {})
    { 'id' => 'C1', 'from' => '5511900000001@c.us', 'isVideo' => false, 'isGroup' => false, 'status' => status }.merge(extra)
  end

  def processar(status, extra = {})
    described_class.new(inbox: inbox, evento: evento(status, extra)).perform
  end

  describe 'ringing' do
    it 'cria a ligação na conversa da linha e faz tocar para quem cuida da conversa' do
      conversation.update!(assignee: agent)
      mensagem = linha

      call = processar('ringing')

      # #3508: a ligação nasce presa à linha da conversa, onde a gravação vai entrar como anexo.
      expect(call).to have_attributes(provider: 'waha', provider_call_id: 'C1', status: 'ringing', conversation_id: conversation.id,
                                      direction: 'incoming', message_id: mensagem.id)
      expect(ActionCable.server).to have_received(:broadcast).with(
        agent.pubsub_token, hash_including(event: 'voice_call.incoming', data: hash_including(provider: 'waha', call_id: 'C1'))
      )
      expect(conversation.reload.additional_attributes).to include('call_status' => 'ringing')
    end

    it 'espera a linha do conector em vez de criar contato ou conversa' do
      expect { expect(processar('ringing')).to eq(:espera) }.not_to change(Call, :count)
    end

    it 'não toca a ligação que já terminou antes do toque chegar' do
      linha
      processar('no_answer', 'reason' => 'caller_cancelled')

      expect { processar('ringing') }.not_to change(Call, :count)
    end

    it 'conta sem a flag ligacoes_no_painel: não cria a ligação nem toca' do
      account.disable_features!('ligacoes_no_painel')
      linha

      expect(processar('ringing')).to be_nil
      expect(Call.count).to eq(0)
    end

    it 'com a chave da caixa desligada no painel, toca só no celular' do
      channel.update!(additional_attributes: channel.additional_attributes.merge('c2y_calls' => false))
      linha

      expect { processar('ringing') }.not_to change(Call, :count)
    end

    it 'o fim que chega enquanto o toque cria o registro: o registro fecha sozinho, sem tocar' do
      ring = linha
      allow(Waha::Ligacoes::LinhaDaConversa).to receive(:achar) do
        described_class.new(inbox: inbox, evento: evento('no_answer', 'reason' => 'caller_cancelled')).perform
        ring
      end

      expect(processar('ringing')).to be_nil
      expect(Call.waha.find_by(provider_call_id: 'C1')).to have_attributes(status: 'no_answer', end_reason: 'not_in_engine')
      expect(ActionCable.server).not_to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.incoming'))
    end

    it 'ignora vídeo e grupo, que o motor não atende' do
      linha

      expect { processar('ringing', 'isVideo' => true) }.not_to change(Call, :count)
    end
  end

  describe 'fim' do
    let!(:ring) { linha }
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                    status: 'in_progress', accepted_by_agent: agent, started_at: 3.minutes.ago)
    end

    it 'encerra, avisa os navegadores e escreve na linha quem atendeu e quanto durou' do
      call
      processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 192)

      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'hangup_remote', duration_seconds: 192)
      expect(ActionCable.server).to have_received(:broadcast).with(
        anything, hash_including(event: 'voice_call.ended', data: hash_including(end_reason: 'hangup_remote'))
      ).at_least(:once)
      expect(ring.reload.content).to eq('Ligação atendida por Marina Alves')
      expect(ring.content_attributes['waha_call_summary']).to include('outcome' => 'accepted', 'ended' => true,
                                                                      'agente' => 'Marina Alves', 'duracao' => 192)
    end

    it 'marca na linha a ligação que caiu' do
      call
      processar('failed', 'reason' => 'agent_disconnected')

      expect(ring.reload.content).to eq('A ligação caiu · Marina Alves')
      expect(ring.content_attributes['waha_call_summary']).to include('caiu' => true)
    end

    it 'marca a atendida no celular' do
      call.update!(status: 'ringing', accepted_by_agent: nil, started_at: nil)
      processar('completed', 'reason' => 'accepted_elsewhere')

      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'accepted_elsewhere')
      expect(ring.reload.content_attributes['waha_call_summary']).to include('outcome' => 'accepted', 'no_celular' => true)
    end

    it 'aplica o fim uma vez só' do
      call
      processar('completed', 'reason' => 'hangup_local', 'durationSeconds' => 10)
      processar('failed', 'reason' => 'media_failed')

      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'hangup_local')
    end

    # #3508: o fim diz se a gravação vem (pending) ou se não houve (skipped); a conversa mostra isso até ela chegar.
    it 'marca a gravação a caminho, ou não gravada' do
      call
      processar('completed', 'reason' => 'hangup_remote', 'recording' => 'pending')
      expect(Waha::Ligacoes::Gravacao.estado(call.reload)).to eq('a_caminho')

      processar('completed', 'reason' => 'hangup_remote', 'recording' => 'skipped')
      expect(Waha::Ligacoes::Gravacao.estado(call.reload)).to eq('nao_gravada')
    end

    it 'não volta a gravação já guardada para "a caminho", e "none" não mostra nada' do
      call.update!(meta: { 'gravacao' => { 'estado' => 'pronta', 'sha256' => 'abc' } })
      processar('completed', 'reason' => 'hangup_remote', 'recording' => 'pending')
      expect(Waha::Ligacoes::Gravacao.estado(call.reload)).to eq('pronta')

      call.update!(meta: {})
      processar('completed', 'reason' => 'hangup_remote', 'recording' => 'none')
      expect(call.reload.meta).not_to have_key('gravacao')
    end

    # #3512: o cliente desligou enquanto ouvia a música.
    it 'fim em espera: o cartão sabe, a linha guarda quanto ele esperou e quem recebia a passagem é avisado' do
      bruno = create(:user, account: account, role: :agent, name: 'Bruno Lima')
      call.update!(meta: { Waha::Ligacoes::Espera::CHAVE => 65.seconds.ago.to_i,
                           Waha::Ligacoes::Passagem::CHAVE => { 'id' => 'p1', 'para' => [bruno.id], 'fase' => 'tocando' } })

      processar('completed', 'reason' => 'hangup_remote', 'onHold' => true)

      expect(call.reload.meta).not_to include(Waha::Ligacoes::Passagem::CHAVE)
      expect(ActionCable.server).to have_received(:broadcast).with(
        anything, hash_including(event: 'voice_call.ended', data: hash_including(em_espera: true))
      ).at_least(:once)
      expect(ActionCable.server).to have_received(:broadcast).with(
        bruno.pubsub_token, hash_including(event: 'voice_call.passagem', data: hash_including(tipo: 'desfeita', motivo: 'cliente_desligou'))
      )
      expect(ring.reload.content_attributes['waha_call_summary']['em_espera']).to be_within(2).of(65)
    end
  end

  describe 'em curso (#3512)' do
    it 'segue a passagem pelo aviso do motor' do
      call = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                           status: 'in_progress', accepted_by_agent: agent, started_at: 1.minute.ago)
      allow(Waha::Ligacoes::Passagem).to receive(:do_motor)

      processar('in_progress', 'onHold' => true, 'sideAttached' => true)

      expect(Waha::Ligacoes::Passagem).to have_received(:do_motor).with(call, hash_including('sideAttached' => true))
    end

    it 'ligação que não está em curso no painel: nada' do
      allow(Waha::Ligacoes::Passagem).to receive(:do_motor)

      processar('in_progress', 'onHold' => true)

      expect(Waha::Ligacoes::Passagem).not_to have_received(:do_motor)
    end
  end
end
