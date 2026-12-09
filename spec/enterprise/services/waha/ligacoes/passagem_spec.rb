require 'rails_helper'

# #3512: passar a ligação da caixa WAHA para um colega, e a volta quando a passagem não acontece.
describe Waha::Ligacoes::Passagem do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account, assignee: marina) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com') }
  let(:bruno) { create(:user, account: account, role: :agent, name: 'Bruno Lima', display_name: 'Bruno Lima', email: 'bruno@example.com') }
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Souza', display_name: 'Ana Souza', email: 'ana@example.com') }
  let(:client) do
    instance_double(Waha::Client, c2y_call_hold: {}, c2y_call_resume: {}, c2y_call_handover: {},
                                  c2y_call_audio_url: 'wss://motor/c2y/calls/audio?token=lado')
  end
  # O motor, consultado agora: quem passou e o colega (lado extra) estão no áudio.
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, client: client, sessao: 's1', encerrar: {},
                                           ligacao: { 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => true })
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'in_progress', accepted_by_agent_id: marina.id, started_at: 1.minute.ago)
  end
  let(:online) { { marina.id.to_s => 'online', bruno.id.to_s => 'online', ana.id.to_s => 'online' } }

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    [marina, bruno, ana].each { |user| create(:inbox_member, user: user, inbox: inbox) }
    allow(Waha::EngineCapabilities).to receive(:hold_calls?).and_return(true)
    # .do_motor e o resgate criam o seu próprio Motor.
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(OnlineStatusTracker).to receive(:get_available_users) { online }
    allow(ActionCable.server).to receive(:broadcast)
  end

  def passagem(quem)
    described_class.new(call: call, agent: quem, motor: motor)
  end

  # Com a conta: o painel descarta o evento sem o `account_id` da conta aberta (#3599).
  def avisos_para(user, tipo)
    have_received(:broadcast).with(user.pubsub_token, hash_including(event: 'voice_call.passagem',
                                                                     data: hash_including(tipo: tipo, account_id: account.id)))
  end

  def guardada
    described_class.de(call.reload)
  end

  describe '#iniciar' do
    it 'põe o cliente na música, toca só para o colega e marca o tempo de atender' do
      expect { passagem(marina).iniciar(bruno, 'direto') }
        .to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'tocando')

      expect(client).to have_received(:c2y_call_hold).with(session: 's1', call_id: 'C1', timeout: 3, max_retries: 0)
      expect(guardada).to include('de' => marina.id, 'de_nome' => 'Marina Alves', 'para' => [bruno.id], 'modo' => 'direto',
                                  'fase' => 'tocando')
      expect(call.meta[Waha::Ligacoes::Espera::CHAVE]).to be_present
      expect(ActionCable.server).to avisos_para(bruno, 'chegou')
      expect(ActionCable.server).not_to avisos_para(ana, 'chegou')
    end

    it 'colega que ficou ocupado: 409 e nada muda no motor' do
      online.delete(bruno.id.to_s)

      expect { passagem(marina).iniciar(bruno, 'direto') }.to raise_error(described_class::ColegaOcupado)
      expect(client).not_to have_received(:c2y_call_hold)
      expect(guardada).to be_nil
    end

    it 'colega de fora da caixa não existe para a passagem (404) e nada muda no motor' do
      de_fora = create(:user, account: account, role: :agent)
      online[de_fora.id.to_s] = 'online'

      expect { passagem(marina).iniciar(de_fora, 'direto') }.to raise_error(ActiveRecord::RecordNotFound)
      expect(client).not_to have_received(:c2y_call_hold)
      expect(guardada).to be_nil
    end

    it 'colega que o funil esconde da conversa não existe para a passagem' do
      # A conversa nasce antes do dublê: o aviso de conversa nova também consulta o funil.
      call
      allow(Crm::Access::Recipients).to receive(:new).and_return(instance_double(Crm::Access::Recipients, blocked_user_ids: [bruno.id]))

      expect { passagem(marina).iniciar(bruno, 'direto') }.to raise_error(ActiveRecord::RecordNotFound)
      expect(ActionCable.server).not_to avisos_para(bruno, 'chegou')
    end

    it 'só quem está com a ligação passa' do
      expect { passagem(ana).iniciar(bruno, 'direto') }.to raise_error(Voice::CallErrors::AlreadyAccepted)
    end

    it 'a espera não entrou: a passagem some e o erro sobe' do
      allow(client).to receive(:c2y_call_hold).and_raise(Waha::Client::Error.new('boom', status: 500))

      expect { passagem(marina).iniciar(bruno, 'direto') }.to raise_error(Voice::CallErrors::CallFailed)
      expect(guardada).to be_nil
    end
  end

  describe 'no direto' do
    before { passagem(marina).iniciar(bruno, 'direto') }

    it 'o colega atende com o áudio de lado extra' do
      expect(passagem(bruno).aceitar).to eq('wss://motor/c2y/calls/audio?token=lado')
      expect(client).to have_received(:c2y_call_audio_url) do |token|
        payload = JSON.parse(Base64.urlsafe_decode64(token.split('.').first))
        expect(payload).to include('v' => 2, 'r' => 'side', 'c' => 'C1')
      end
      expect(guardada).to include('fase' => 'conectando', 'aceito_por' => bruno.id)
    end

    it 'conectou, a ligação e a conversa passam para o colega' do
      passagem(bruno).aceitar
      passagem(bruno).conectou

      expect(client).to have_received(:c2y_call_handover).with(session: 's1', call_id: 'C1')
      expect(call.reload).to have_attributes(accepted_by_agent_id: bruno.id)
      expect(call.meta).to include('passada_por' => 'Marina Alves')
      expect(call.meta).not_to include(described_class::CHAVE, Waha::Ligacoes::Espera::CHAVE)
      expect(conversation.reload.assignee_id).to eq(bruno.id)
      expect(ActionCable.server).to avisos_para(marina, 'passada')
    end

    it 'outro atendente não aceita a passagem que não é para ele' do
      expect { passagem(ana).aceitar }.to raise_error(described_class::Mudou)
    end

    it '"Agora não": o cliente volta para quem passou, que vê o motivo' do
      passagem(bruno).recusar

      expect(client).to have_received(:c2y_call_resume).with(session: 's1', call_id: 'C1')
      expect(guardada).to be_nil
      expect(call.meta).not_to include(Waha::Ligacoes::Espera::CHAVE)
      expect(ActionCable.server).to have_received(:broadcast)
        .with(marina.pubsub_token, hash_including(data: hash_including(tipo: 'desfeita', motivo: 'nao_pode', colega: 'Bruno Lima')))
    end

    it 'o colega não atendeu em 30 s: volta para quem passou' do
      passagem(marina).venceu(guardada['id'], 'tocando')

      expect(client).to have_received(:c2y_call_resume)
      expect(ActionCable.server).to have_received(:broadcast)
        .with(marina.pubsub_token, hash_including(data: hash_including(tipo: 'desfeita', motivo: 'nao_atendeu')))
    end

    it 'o tempo vencido de uma fase que já passou não faz nada' do
      id = guardada['id']
      passagem(bruno).aceitar

      passagem(marina).venceu(id, 'tocando')

      expect(client).not_to have_received(:c2y_call_resume)
      expect(guardada).to include('fase' => 'conectando')
    end

    it 'quem passou cancela ("Voltar para o cliente")' do
      passagem(marina).cancelar

      expect(client).to have_received(:c2y_call_resume)
      expect(ActionCable.server).to avisos_para(bruno, 'desfeita')
    end

    it 'o lado extra caiu antes da troca: o motor responde 409 e o cliente volta para quem passou' do
      allow(client).to receive(:c2y_call_handover).and_raise(Waha::Client::Error.new('x', status: 409, motivo: 'no_side'))
      passagem(bruno).aceitar

      expect { passagem(bruno).conectou }.to raise_error(described_class::Mudou)
      expect(call.reload.accepted_by_agent_id).to eq(marina.id)
      expect(client).to have_received(:c2y_call_resume)
    end

    it 'a ligação acabou no meio da troca (409 call_ended): a passagem não volta para quem passou' do
      allow(client).to receive(:c2y_call_handover).and_raise(Waha::Client::Error.new('x', status: 409, motivo: 'call_ended'))
      passagem(bruno).aceitar

      expect { passagem(bruno).conectou }.to raise_error(described_class::Mudou)
      expect(client).not_to have_received(:c2y_call_resume)
      expect(client).to have_received(:c2y_call_handover).once
    end

    it 'o socket do colega abriu, mas o lado extra ainda não está no motor: nada muda até o aviso do motor' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => false })
      passagem(bruno).aceitar
      passagem(bruno).conectou

      expect(client).not_to have_received(:c2y_call_handover)
      expect(guardada).to include('fase' => 'conectando')

      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => true })
      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true, 'sideAttached' => true })

      expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
    end

    it 'o aviso do motor atrasou além dos 10 s, mas o lado extra está lá: o vigia confere e a ligação passa' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => false })
      passagem(bruno).aceitar
      passagem(bruno).conectou
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => true })

      passagem(marina).venceu(guardada['id'], 'conectando')

      expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
    end

    it 'a troca marca o vigia da fase "trocando"' do
      passagem(bruno).aceitar

      expect { passagem(bruno).conectou }.to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'trocando')
    end

    it 'a troca falhou no motor (5xx): tenta de novo uma vez e, na segunda falha, o cliente volta para quem passou' do
      allow(client).to receive(:c2y_call_handover).and_raise(Waha::Client::Error.new('boom', status: 500))
      passagem(bruno).aceitar

      expect { passagem(bruno).conectou }.to raise_error(described_class::Mudou)
      expect(client).to have_received(:c2y_call_handover).twice
      expect(guardada).to be_nil
      expect(call.reload.accepted_by_agent_id).to eq(marina.id)
      expect(client).to have_received(:c2y_call_resume)
      expect(ActionCable.server).to have_received(:broadcast)
        .with(marina.pubsub_token, hash_including(data: hash_including(tipo: 'desfeita', motivo: 'falhou')))
    end

    it 'a primeira tentativa da troca falhou e a segunda deu certo: a ligação passa' do
      tentativas = 0
      allow(client).to receive(:c2y_call_handover) do
        tentativas += 1
        raise Waha::Client::Error.new('boom', status: 502) if tentativas == 1

        {}
      end
      passagem(bruno).aceitar
      passagem(bruno).conectou

      expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
    end

    it 'a troca ficou presa sem resposta do motor: o vigia devolve o cliente a quem passou' do
      passagem(bruno).aceitar
      presa = guardada.merge('fase' => 'trocando')
      call.update!(meta: call.meta.merge(described_class::CHAVE => presa))

      passagem(marina).venceu(presa['id'], 'trocando')

      expect(guardada).to be_nil
      expect(client).to have_received(:c2y_call_resume)
    end

    it 'quem recebe a passagem e estava em outra ligação: a outra acaba antes de o áudio dele abrir' do
      outra = create(:call, account: account, inbox: inbox, provider: :waha, provider_call_id: 'C2', status: 'in_progress',
                            conversation: create(:conversation, inbox: inbox, account: account),
                            accepted_by_agent_id: bruno.id, started_at: 2.minutes.ago)

      passagem(bruno).aceitar

      expect(motor).to have_received(:encerrar).with('C2')
      expect(outra.reload.status).to eq('completed')
    end
  end

  describe 'no falar antes' do
    before do
      passagem(marina).iniciar(bruno, 'falar_antes')
      passagem(bruno).aceitar
      passagem(bruno).conectou
    end

    it 'os dois conversam; a troca só sai quando quem passou conclui' do
      expect(guardada).to include('fase' => 'falando')
      expect(client).not_to have_received(:c2y_call_handover)
      expect(ActionCable.server).to avisos_para(marina, 'falando')

      expect { passagem(bruno).concluir }.to raise_error(described_class::Mudou)
      passagem(marina).concluir

      expect(client).to have_received(:c2y_call_handover)
      expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
    end

    it 'o colega saiu do áudio (sideAttached false): a passagem se desfaz' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => false })
      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true, 'sideAttached' => false })

      expect(guardada).to be_nil
      expect(client).to have_received(:c2y_call_resume)
    end

    it 'aviso atrasado do motor (sideAttached false de antes do colega entrar): a conversa a dois segue' do
      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true, 'sideAttached' => false })

      expect(guardada).to include('fase' => 'falando')
      expect(client).not_to have_received(:c2y_call_resume)
    end
  end

  describe 'quem passou sumiu (regra de 09/12)' do
    let(:motor) do
      instance_double(Waha::Ligacoes::Motor, client: client, sessao: 's1', encerrar: {},
                                             ligacao: { 'id' => 'C1', 'audioAttached' => false, 'sideAttached' => true })
    end

    before { passagem(marina).iniciar(bruno, 'direto') }

    # O colega não atendeu; quem passou continua fora depois dos 5 s de tolerância.
    def ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      passagem(marina).venceu(guardada['id'], 'conferindo')
    end

    it 'confere de novo em 5 s se quem passou voltou' do
      expect { passagem(marina).venceu(guardada['id'], 'tocando') }
        .to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'conferindo')
      expect(guardada).to include('fase' => 'conferindo', 'motivo' => 'nao_atendeu')
    end

    it 'quem passou continua fora: toca de novo para ele por 30 s' do
      passagem(marina).venceu(guardada['id'], 'tocando')
      expect { passagem(marina).venceu(guardada['id'], 'conferindo') }
        .to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'tocando')
      expect(client).not_to have_received(:c2y_call_resume)
      expect(guardada).to include('rodada' => 'quem_passou', 'para' => [marina.id], 'modo' => 'direto', 'de_nome' => 'Marina Alves')
      expect(ActionCable.server).to avisos_para(marina, 'chegou')
    end

    it 'depois toca para os livres da caixa por 60 s' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      expect(guardada).to include('rodada' => 'livres')
      expect(guardada['para']).to contain_exactly(bruno.id, ana.id)
    end

    it 'sem ninguém nos livres, o painel encerra e a linha diz que ninguém pôde atender' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      allow(Waha::Ligacoes::LinhaDaConversa).to receive(:atualizar!)
      passagem(marina).venceu(guardada['id'], 'tocando')
      expect(motor).to have_received(:encerrar).with('C1')
      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'hold_abandoned')
      # Quem encerrou foi o painel: a linha diz que ninguém pôde atender, não que o cliente desligou na espera.
      expect(Waha::Ligacoes::LinhaDaConversa).to have_received(:atualizar!) do |_inbox, id, estado, campos|
        expect([id, estado]).to eq(%w[C1 ended])
        expect(campos).to include('sem_ninguem' => be_present)
        expect(campos).not_to have_key('em_espera')
      end
    end

    it 'no resgate, quem recusa só sai da lista; o último a recusar passa para a próxima rodada' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')

      passagem(ana).recusar
      expect(guardada['para']).to eq([bruno.id])

      passagem(bruno).recusar
      expect(call.reload.status).to eq('completed')
    end

    it 'no resgate, o último recusou mas outro já atendeu no meio: a ligação não cai (#3599)' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      lida = guardada
      passagem(ana).recusar
      passagem(bruno).aceitar

      # A recusa de Bruno lida antes de ele mesmo atender em outra aba: a passagem já não está mais tocando.
      expect { passagem(bruno).send(:sair_do_resgate, lida.merge('para' => [bruno.id])) }.to raise_error(described_class::Mudou)

      expect(call.reload.status).to eq('in_progress')
      expect(guardada).to include('fase' => 'conectando', 'aceito_por' => bruno.id)
    end

    it 'no resgate, quem atende fica com a ligação' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')

      passagem(ana).aceitar
      passagem(ana).conectou

      expect(call.reload.accepted_by_agent_id).to eq(ana.id)
      expect(ActionCable.server).to avisos_para(bruno, 'atendida')
    end

    it 'nos livres, quem atende e não conecta em 10 s devolve a rodada aos outros pelo tempo que falta' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      passagem(ana).aceitar
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => false, 'sideAttached' => false })

      expect { passagem(marina).venceu(guardada['id'], 'conectando') }
        .to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'tocando')
      expect(guardada).to include('rodada' => 'livres', 'para' => [bruno.id], 'fase' => 'tocando')
      expect(call.reload.status).to eq('in_progress')
      # Bruno: a passagem direta, a abertura dos livres e agora a devolução da rodada.
      expect(ActionCable.server).to avisos_para(bruno, 'chegou').exactly(3).times
    end

    it 'nos livres, "Agora não" depois de atender devolve a rodada; sem tempo sobrando, encerra' do
      ate_o_resgate
      passagem(marina).venceu(guardada['id'], 'tocando')
      passagem(ana).aceitar
      passagem(ana).recusar
      expect(guardada).to include('para' => [bruno.id])

      travel(61.seconds) do
        passagem(bruno).aceitar
        passagem(bruno).recusar
      end

      expect(call.reload).to have_attributes(status: 'completed', end_reason: 'hold_abandoned')
    end

    it 'a volta para quem passou falhou no motor: segue o resgate, ninguém fica preso na música' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true })
      allow(client).to receive(:c2y_call_resume).and_raise(Waha::Client::Error.new('boom', status: 500))

      passagem(marina).venceu(guardada['id'], 'tocando')

      expect(guardada).to include('rodada' => 'quem_passou', 'para' => [marina.id])
    end

    it 'a ligação acabou enquanto voltava para quem passou (409 call_ended): não toca de novo para ninguém' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true })
      allow(client).to receive(:c2y_call_resume).and_raise(Waha::Client::Error.new('x', status: 409, motivo: 'call_ended'))

      expect { passagem(marina).venceu(guardada['id'], 'tocando') }.not_to have_enqueued_job(Waha::Ligacoes::PassagemJob)
      expect(guardada.to_h).not_to include('rodada')
    end

    it 'quem passou voltou ao áudio dentro dos 5 s: o cliente volta para ele, sem resgate' do
      passagem(marina).venceu(guardada['id'], 'tocando')
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => true })
      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true, 'audioAttached' => true })

      expect(client).to have_received(:c2y_call_resume)
      expect(guardada).to be_nil
    end

    it 'o motor sem o campo conta como fora (só true explícito vale)' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1' })

      expect { passagem(marina).venceu(guardada['id'], 'tocando') }
        .to have_enqueued_job(Waha::Ligacoes::PassagemJob).with(call.id, anything, 'conferindo')
    end
  end

  describe 'recarregou a página no meio da passagem (Dados.da_retomada, #3599)' do
    def retomada(quem)
      Waha::Ligacoes::Dados.da_retomada(call.reload, quem)[:passagem]
    end

    it 'quem passou volta chamando o colega, e depois conversando com ele no falar antes' do
      passagem(marina).iniciar(bruno, 'falar_antes')
      expect(retomada(marina)).to include(fase: 'tocando', modo: 'falar_antes', colega: 'Bruno Lima', desde: be_present)

      passagem(bruno).aceitar
      passagem(bruno).conectou
      expect(retomada(marina)).to include(fase: 'falando', colega: 'Bruno Lima')
    end

    it 'só para quem passou: o colega, o toque e quem vê a conversa não recebem a passagem' do
      passagem(marina).iniciar(bruno, 'direto')

      expect(retomada(bruno)).to be_nil
      expect(Waha::Ligacoes::Dados.de(call.reload)).not_to have_key(:passagem)
    end

    it 'no resgate e conferindo, o cartão volta para a espera (sem passagem)' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'audioAttached' => false })
      passagem(marina).iniciar(bruno, 'direto')
      passagem(marina).venceu(guardada['id'], 'tocando')
      expect(guardada).to include('fase' => 'conferindo')
      expect(retomada(marina)).to be_nil

      passagem(marina).venceu(guardada['id'], 'conferindo')
      expect(guardada).to include('rodada' => 'quem_passou')
      expect(retomada(marina)).to be_nil
    end
  end

  describe '.do_motor' do
    it 'o lado extra entrou: vale como o "conectou" do navegador do colega' do
      passagem(marina).iniciar(bruno, 'direto')
      passagem(bruno).aceitar

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true, 'sideAttached' => true })

      expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
    end

    it 'sem passagem: a resposta do "pôr em espera" se perdeu e o motor pôs: o cartão de quem está com a ligação fica em espera' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'onHold' => true, 'heldAt' => 1_765_300_000 })

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true })

      expect(call.reload.meta[Waha::Ligacoes::Espera::CHAVE]).to eq(1_765_300_000)
      expect(ActionCable.server).to have_received(:broadcast).with(
        marina.pubsub_token, hash_including(data: hash_including(tipo: 'espera', em_espera_desde: 1_765_300_000))
      )
    end

    it 'sem passagem: a resposta do "voltar para o cliente" se perdeu e o motor voltou: o cartão sai da espera' do
      call.update!(meta: { Waha::Ligacoes::Espera::CHAVE => 1_765_300_000 })
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'onHold' => false })

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => false })

      expect(call.reload.meta).not_to have_key(Waha::Ligacoes::Espera::CHAVE)
      expect(ActionCable.server).to avisos_para(marina, 'espera')
    end

    it 'sem passagem: o painel mudou a espera durante a consulta ao motor: a consulta velha não grava' do
      allow(motor).to receive(:ligacao) do
        call.reload.update!(meta: { Waha::Ligacoes::Espera::MUDOU => Time.zone.now.to_f + 1 })
        { 'id' => 'C1', 'onHold' => true, 'heldAt' => 1_765_300_000 }
      end

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true })

      expect(call.reload.meta).not_to have_key(Waha::Ligacoes::Espera::CHAVE)
      expect(ActionCable.server).not_to avisos_para(marina, 'espera')
    end

    it 'sem passagem: motor e painel concordam: o aviso repete a espera ao cartão, sem consultar o motor' do
      call.update!(meta: { Waha::Ligacoes::Espera::CHAVE => 1_765_300_000 })

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true })

      expect(motor).not_to have_received(:ligacao)
      expect(ActionCable.server).to have_received(:broadcast).with(
        marina.pubsub_token, hash_including(data: hash_including(tipo: 'espera', em_espera_desde: 1_765_300_000))
      )
    end

    it 'sem passagem: aviso atrasado de espera que o motor já não confirma: nada muda' do
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'onHold' => false })

      described_class.do_motor(call, { 'status' => 'in_progress', 'onHold' => true })

      expect(call.reload.meta.to_h).not_to have_key(Waha::Ligacoes::Espera::CHAVE)
      expect(ActionCable.server).not_to avisos_para(marina, 'espera')
    end

    it 'a música própria faltou no motor: pede o reenvio' do
      musica = instance_double(Waha::Ligacoes::Musica, reenviar_depois: nil)
      allow(Waha::Ligacoes::Musica).to receive(:new).with(inbox).and_return(musica)

      described_class.do_motor(call, { 'status' => 'in_progress', 'music' => 'fallback' })

      expect(musica).to have_received(:reenviar_depois)
    end
  end
end
