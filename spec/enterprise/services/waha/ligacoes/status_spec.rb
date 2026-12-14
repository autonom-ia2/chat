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
    it 'pergunta se a agente de IA atende (#3530), além de tocar para a equipe' do
      decisao = instance_double(Waha::Ligacoes::Ia::Decisao)
      allow(decisao).to receive(:agendar) { |antes_de_atender:| antes_de_atender.call }
      allow(Waha::Ligacoes::Ia::Decisao).to receive(:new).and_return(decisao)
      conversation.update!(assignee: agent)
      linha

      call = processar('ringing')

      expect(Waha::Ligacoes::Ia::Decisao).to have_received(:new).with(call)
      expect(ActionCable.server).to have_received(:broadcast).with(agent.pubsub_token, hash_including(event: 'voice_call.incoming'))
    end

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

    it 'grava quem está ouvindo (#3890) e esvazia a lista no fim' do
      call
      supervisora = create(:user, account: account, role: :administrator, name: 'Ana', display_name: 'Ana')
      allow(Waha::Ligacoes::Passagem).to receive(:do_motor)

      processar('in_progress', 'listeners' => ["u#{supervisora.id}"])
      expect(Waha::Ligacoes::Ouvintes.dados(call.reload)).to eq([{ user_id: supervisora.id, nome: 'Ana' }])

      processar('completed', 'reason' => 'hangup_remote', 'listeners' => ["u#{supervisora.id}"])
      expect(Waha::Ligacoes::Ouvintes.de(call.reload)).to eq([])
      expect(Enterprise::AuditLog.where(auditable: call, action: 'listen_end').count).to eq(1)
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

    # #3530 + #3512: a ligação da agente de IA nunca diz "desligou enquanto esperava". Quem põe em espera é quem atendeu
    # (Espera#conferir_dono!), e a da IA não tem atendente da equipe: a linha não leva em_espera nem se o motor disser onHold.
    describe 'ligação que a agente de IA atendeu' do
      let(:agente_ia) { criar_principal(account, nome: 'Bia') }

      before { call.update!(accepted_by_agent: nil, meta: { Waha::Ligacoes::Ia::Atendimento::MARCA => agente_ia.id }) }

      it 'escreve na linha a agente e quanto durou, sem espera, quando o cliente desliga' do
        processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75)

        resumo = ring.reload.content_attributes['waha_call_summary']
        expect(resumo).to include('outcome' => 'accepted', 'ended' => true, 'agente' => 'Bia', 'duracao' => 75)
        expect(resumo).not_to have_key('em_espera')
      end

      # #3606 (P6): o resumo sai das falas logo depois do fim, sem esperar a gravação.
      it 'com as falas guardadas, pede o resumo no fim e marca que ele está sendo feito' do
        call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::FALAS => [{ 'lado' => 'cliente', 'texto' => 'Quero cotar', 't' => 1 }])

        expect { processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75) }
          .to have_enqueued_job(Waha::Ligacoes::ResumoJob).with(call.id)
        expect(Waha::Ligacoes::Resumo.estado(call.reload)).to eq('fazendo')
        expect(call.meta[Waha::Ligacoes::Ia::Ligacao::FALAS]).to be_present
      end

      it 'sem falas, não pede resumo' do
        expect { processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75) }
          .not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
        expect(Waha::Ligacoes::Resumo.estado(call.reload)).to be_nil
      end

      it 'não pede outro quando o resumo já tem estado' do
        call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::FALAS => [{ 'lado' => 'cliente', 'texto' => 'Oi', 't' => 1 }],
                         Waha::Ligacoes::Resumo::CHAVE => { 'estado' => 'pronto', 'quis' => 'Cotar' })

        expect { processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75) }
          .not_to have_enqueued_job(Waha::Ligacoes::ResumoJob)
      end

      it 'não marca espera na linha nem se o motor mandar onHold' do
        processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75, 'onHold' => true, 'heldAt' => 1.minute.ago.to_i)

        expect(ring.reload.content_attributes['waha_call_summary']).not_to have_key('em_espera')
      end

      it 'o cartão "encerrada" também não diz espera, nem se o motor mandar onHold' do
        processar('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 75, 'onHold' => true, 'heldAt' => 1.minute.ago.to_i)

        expect(ActionCable.server).to have_received(:broadcast).with(
          anything, hash_including(event: 'voice_call.ended', data: hash_including(em_espera: false))
        ).at_least(:once)
        expect(ActionCable.server).not_to have_received(:broadcast).with(
          anything, hash_including(event: 'voice_call.ended', data: hash_including(em_espera: true))
        )
      end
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

  # #3509: a ligação feita pelo atendente. O `Call` e a linha já existem (Waha::Ligacoes::Ligar); o motor manda
  # `direction: outgoing`.
  describe 'ligação feita (direction: outgoing)' do
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                    direction: :outgoing, status: 'ringing', accepted_by_agent: agent)
    end
    let(:linha_de_saida) { Waha::Ligacoes::LinhaDeSaida.criar!(call, agent) }

    def de_saida(status, extra = {})
      processar(status, { 'direction' => 'outgoing' }.merge(extra))
    end

    def resumo
      linha_de_saida.reload.content_attributes['waha_call_summary']
    end

    before { linha_de_saida }

    it 'a linha nasce chamando, com quem ligou' do
      expect(linha_de_saida.content).to eq('Ligação feita por Marina Alves')
      expect(resumo).to include('call_id' => 'C1', 'outcome' => 'ringing', 'direcao' => 'saida', 'agente' => 'Marina Alves')
    end

    it 'chamando e tocando no cliente não fazem tocar ninguém no painel' do
      de_saida('ringing', 'reason' => 'calling')
      de_saida('ringing', 'reason' => 'peer_ringing')

      expect(ActionCable.server).not_to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.incoming'))
      expect(call.reload.status).to eq('ringing')
    end

    it 'o cliente atendeu: em curso desde o answeredAt, avisa o navegador e a linha passa a atendida' do
      de_saida('in_progress', 'answeredAt' => 1_700_000_000)

      expect(call.reload).to have_attributes(status: 'in_progress', started_at: Time.zone.at(1_700_000_000))
      expect(ActionCable.server).to have_received(:broadcast).with(
        anything, hash_including(event: 'voice_call.accepted', data: hash_including(id: call.id, accepted_by_agent_id: agent.id))
      ).at_least(:once)
      expect(resumo).to include('outcome' => 'accepted', 'direcao' => 'saida')
    end

    it 'atendeu e encerrou: a linha guarda a duração' do
      de_saida('in_progress', 'answeredAt' => 2.minutes.ago.to_i)
      de_saida('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 192)

      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'hangup_remote', duration_seconds: 192)
      expect(resumo).to include('outcome' => 'accepted', 'ended' => true, 'duracao' => 192)
      expect(linha_de_saida.reload.content).to eq('Ligação feita por Marina Alves')
    end

    it 'o aviso de que atendeu se perdeu, mas encerrou com duração: a linha guarda a conversa, não "não atendeu"' do
      de_saida('completed', 'reason' => 'hangup_remote', 'durationSeconds' => 192)

      expect(resumo).to include('outcome' => 'accepted', 'ended' => true, 'duracao' => 192)
      expect(resumo).not_to have_key('motivo')
    end

    it 'fim com motivo que a linha não conhece (o motor perdeu a ligação): a linha ainda diz que não houve conversa' do
      de_saida('no_answer', 'reason' => 'not_in_engine')

      expect(resumo).to include('outcome' => 'missed', 'motivo' => 'nao_atendeu')
    end

    # #3512 na ligação feita: espera e passagem.
    it 'o cliente desligou na música: a linha guarda quanto ele esperou' do
      de_saida('in_progress')
      call.reload.update!(meta: { Waha::Ligacoes::Espera::CHAVE => 65.seconds.ago.to_i })
      de_saida('completed', 'reason' => 'hangup_remote', 'onHold' => true)

      expect(resumo['em_espera']).to be_within(2).of(65)
    end

    it 'passada a um colega: a linha continua dizendo quem ligou' do
      Waha::Ligacoes::LinhaDaConversa.atualizar!(inbox, 'C1', 'answered', 'agente' => 'Bruno Lima', 'passada_por' => 'Marina Alves')

      expect(linha_de_saida.reload.content).to eq('Ligação feita por Marina Alves')
      expect(resumo).to include('agente' => 'Bruno Lima', 'feita_por' => 'Marina Alves', 'direcao' => 'saida')
    end

    it 'atendeu e caiu: a linha marca que caiu' do
      de_saida('in_progress')
      de_saida('failed', 'reason' => 'agent_disconnected')

      expect(resumo).to include('ended' => true, 'caiu' => true)
    end

    {
      %w[no_answer busy] => %w[missed ocupado],
      %w[rejected rejected_remote] => %w[rejected recusada],
      %w[no_answer ringing_timeout] => %w[missed nao_atendeu],
      %w[no_answer unreachable] => %w[missed nao_chegou],
      %w[no_answer cancelled_here] => %w[missed cancelada],
      # O áudio que não subiu ou a sessão que parou antes de o cliente atender: "a ligação caiu", como no cartão.
      %w[failed agent_disconnected] => %w[missed caiu],
      %w[failed session_stopped] => %w[missed caiu],
      %w[failed media_failed] => %w[missed caiu]
    }.each do |(status, motivo), (outcome, na_linha)|
      it "não falou (#{status}/#{motivo}): encerra e a linha diz por quê" do
        de_saida(status, 'reason' => motivo)

        expect(call.reload).to have_attributes(status: status, end_reason: motivo)
        expect(resumo).to include('outcome' => outcome, 'motivo' => na_linha, 'direcao' => 'saida')
        expect(ActionCable.server).to have_received(:broadcast).with(
          anything, hash_including(event: 'voice_call.ended', data: hash_including(end_reason: motivo))
        ).at_least(:once)
      end
    end

    it 'a linha da ligação feita sem resposta nunca reabre a conversa' do
      de_saida('no_answer', 'reason' => 'ringing_timeout')

      expect(Waha::RichNative::CallReopen.reopens?(linha_de_saida.reload)).to be(false)
    end

    it 'o aviso que chega antes do registro fica guardado, sem criar nada nem pedir para tentar de novo' do
      evento_cedo = evento('in_progress', 'id' => 'C9', 'direction' => 'outgoing')

      expect { expect(described_class.new(inbox: inbox, evento: evento_cedo).perform).to be_nil }.not_to change(Call, :count)
      guardados = Redis::Alfred.lrange(Waha::Ligacoes::AvisosDeSaida.chave(inbox.id, 'C9'))
      expect(guardados.map { |aviso| JSON.parse(aviso) }).to contain_exactly(include('status' => 'in_progress', 'id' => 'C9'))
      expect(guardados.first).not_to include('5511900000001')
    ensure
      Redis::Alfred.delete(Waha::Ligacoes::AvisosDeSaida.chave(inbox.id, 'C9'))
    end

    it 'o aviso guardado é aplicado quando o registro aparece, mesmo minutos depois (o Ligar pode levar mais de 30 s)' do
      evento_cedo = evento('in_progress', 'id' => 'C9', 'direction' => 'outgoing', 'answeredAt' => 1_700_000_000)
      described_class.new(inbox: inbox, evento: evento_cedo).perform
      depois = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C9',
                             direction: :outgoing, status: 'ringing', accepted_by_agent: agent)
      Waha::Ligacoes::LinhaDeSaida.criar!(depois, agent)

      travel(2.minutes) { Waha::Ligacoes::AvisosDeSaida.aplicar!(inbox, 'C9') }

      expect(depois.reload).to have_attributes(status: 'in_progress', started_at: Time.zone.at(1_700_000_000))
      expect(Redis::Alfred.get(Waha::Ligacoes::AvisosDeSaida.chave(inbox.id, 'C9'))).to be_nil
    end

    it 'o registro gravado entre a busca e a guarda: o aviso é aplicado na hora' do
      depois = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C9',
                             direction: :outgoing, status: 'ringing', accepted_by_agent: agent)
      status = described_class.new(inbox: inbox, evento: evento('no_answer', 'id' => 'C9', 'direction' => 'outgoing', 'reason' => 'busy'))
      allow(status).to receive(:registro).and_return(nil)

      status.perform

      expect(depois.reload).to have_attributes(status: 'no_answer', end_reason: 'busy')
    end
  end
end
