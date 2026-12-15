require 'rails_helper'

describe Waha::Ligacoes::Ouvintes do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:marina) { create(:user, account: account, role: :administrator, name: 'Marina', display_name: 'Marina') }
  let(:paulo) { create(:user, account: account, role: :agent, name: 'Paulo', display_name: 'Paulo') }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'in_progress')
  end

  before { allow(ActionCable.server).to receive(:broadcast) }

  it 'grava quem entrou com o nome e avisa quem vê a conversa' do
    described_class.registrar!(call, ["u#{marina.id}", "u#{paulo.id}"])

    expect(described_class.dados(call.reload)).to eq([{ user_id: marina.id, nome: 'Marina' }, { user_id: paulo.id, nome: 'Paulo' }])
    expect(ActionCable.server).to have_received(:broadcast)
      .with(anything, hash_including(event: 'voice_call.ouvintes', data: hash_including(ouvintes: described_class.dados(call))))
      .at_least(:once)
  end

  it 'quem entra junto fica na ordem do motor, não na do banco' do
    marina
    described_class.registrar!(call, ["u#{paulo.id}", "u#{marina.id}"])

    expect(described_class.de(call.reload).pluck('nome')).to eq(%w[Paulo Marina])
  end

  it 'quem saiu ganha listen_end no histórico, com quanto ouviu; quem ficou guarda a hora em que entrou' do
    travel_to(Time.zone.at(1_800_000_000)) { described_class.registrar!(call, ["u#{marina.id}", "u#{paulo.id}"]) }

    travel_to(Time.zone.at(1_800_000_090)) { described_class.registrar!(call, ["u#{paulo.id}"]) }

    ficou = { 'id' => "u#{paulo.id}", 'user_id' => paulo.id, 'nome' => 'Paulo', 'desde' => 1_800_000_000 }
    expect(described_class.de(call.reload)).to eq([ficou])
    linha = Enterprise::AuditLog.find_by(auditable: call, action: 'listen_end')
    expect(linha.user).to eq(marina)
    expect(linha.audited_changes).to include('duracao' => 90, 'display_id' => conversation.display_id)
  end

  it 'a mesma lista não grava nem avisa de novo; id que não é de pessoa da conta fica de fora' do
    allow(call).to receive(:broadcast_voice_call_event)
    described_class.registrar!(call, ["u#{marina.id}"])

    described_class.registrar!(call, ["u#{marina.id}", 'u999999', 'x'])

    expect(call).to have_received(:broadcast_voice_call_event).once
    expect(described_class.de(call.reload).pluck('id')).to eq(["u#{marina.id}"])
  end

  it 'a ligação que acabou fica sem ninguém ouvindo' do
    described_class.registrar!(call, ["u#{marina.id}"])
    call.update!(status: 'completed')

    perform_enqueued_jobs(only: Waha::Ligacoes::OuvintesDoFimJob) { described_class.acabou!(call) }

    expect(described_class.de(call.reload)).to eq([])
    expect(Enterprise::AuditLog.where(auditable: call, action: 'listen_end').count).to eq(1)
  end

  it 'o fim sem ninguém ouvindo nem trava a ligação nem chama o job' do
    call.update!(status: 'completed')
    allow(call).to receive(:with_lock)

    expect { described_class.acabou!(call) }.not_to have_enqueued_job(Waha::Ligacoes::OuvintesDoFimJob)
    expect(call).not_to have_received(:with_lock)
  end

  it 'o fim que volta atrás não tira ninguém: o job só entra na fila depois do commit' do
    described_class.registrar!(call, ["u#{marina.id}"])

    expect do
      Call.transaction(requires_new: true) do
        described_class.acabou!(call)
        raise ActiveRecord::Rollback
      end
    end.not_to have_enqueued_job(Waha::Ligacoes::OuvintesDoFimJob)
    expect(described_class.de(call.reload).pluck('user_id')).to eq([marina.id])
  end

  # O fim roda com a linha travada, dentro da transação de quem encerra: um erro do ouvinte ali voltaria o fim inteiro.
  it 'a ligação fecha mesmo com a saída dos ouvintes dando erro' do
    described_class.registrar!(call, ["u#{marina.id}"])
    allow(described_class).to receive(:registrar!).and_raise(ActiveRecord::StatementInvalid, 'falhou')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    perform_enqueued_jobs(only: Waha::Ligacoes::OuvintesDoFimJob) do
      call.with_lock { Waha::Ligacoes::Fim.encerrar!(call, 'completed') }
    end

    expect(call.reload.status).to eq('completed')
    expect(call.meta['ended_at']).to be_present
    expect(tracker).to have_received(:capture_exception)
  end

  it 'a lista vazia confere a leitura travada: o ouvinte gravado por outro aviso sai' do
    described_class.registrar!(Call.find(call.id), ["u#{marina.id}"])

    described_class.registrar!(call, [])

    expect(described_class.de(call.reload)).to eq([])
  end

  it 'o aviso mais velho que chega depois não traz de volta quem já saiu' do
    described_class.registrar!(call, [], vez: 2)
    described_class.registrar!(call, ["u#{marina.id}"], vez: 1)

    expect(described_class.de(call.reload)).to eq([])

    described_class.registrar!(call, ["u#{marina.id}"], vez: 3)
    expect(described_class.de(call.reload).pluck('user_id')).to eq([marina.id])
  end

  it 'lê a lista e a vez do status do socket, e nil quando ele não traz' do
    expect(described_class.do_status({ 'type' => 'status', 'call' => { 'listeners' => ['u1', 2], 'listenersSeq' => 4 } })).to eq([%w[u1 2], 4])
    expect(described_class.do_status({ 'type' => 'status', 'call' => { 'listeners' => nil } })).to eq([[], nil])
    expect(described_class.do_status({ 'type' => 'status', 'call' => { 'status' => 'in_progress' } })).to be_nil
    expect(described_class.do_status({ 'type' => 'other', 'call' => { 'listeners' => [] } })).to be_nil
  end
end
