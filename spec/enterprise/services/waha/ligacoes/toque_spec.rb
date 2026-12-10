require 'rails_helper'

# #3601 (C6 da #3606) — para quem a ligação da caixa WAHA toca quando a conversa tem dona.
describe Waha::Ligacoes::Toque do
  let(:account) { create(:account) }
  # A caixa WAHA de verdade (Channel::Api com provider waha): é por onde a ligação passa em produção.
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:dona) { create(:user, account: account, role: :agent) }
  let(:colega) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end

  before do
    create(:inbox_member, user: dona, inbox: inbox)
    create(:inbox_member, user: colega, inbox: inbox)
    allow(ActionCable.server).to receive(:broadcast)
  end

  def no_painel(user)
    OnlineStatusTracker.update_presence(account.id, 'User', user.id)
    OnlineStatusTracker.set_status(account.id, user.id, 'online')
  end

  def tocou_para?(user)
    described_class.new(call).send(:canais).include?(user.pubsub_token)
  end

  it 'a dona com o painel aberto: toca só para ela' do
    conversation.update!(assignee: dona)
    no_painel(dona)
    no_painel(colega)

    expect(tocou_para?(dona)).to be(true)
    expect(tocou_para?(colega)).to be(false)
  end

  it 'a dona fora do painel: toca para ela e para quem está online na caixa' do
    conversation.update!(assignee: dona)
    no_painel(colega)

    described_class.new(call).tocar

    expect(ActionCable.server).to have_received(:broadcast).with(dona.pubsub_token, hash_including(event: 'voice_call.incoming'))
    expect(ActionCable.server).to have_received(:broadcast).with(colega.pubsub_token, hash_including(event: 'voice_call.incoming'))
  end

  it 'a dona fora do painel e ninguém online: toca para a equipe da caixa e os administradores' do
    conversation.update!(assignee: dona)
    admin = create(:user, account: account, role: :administrator)

    expect([dona, colega, admin].map { |user| tocou_para?(user) }).to all(be(true))
  end

  it 'a dona fora do painel com o status "online" que não cai sozinho: não conta como online, a reserva recebe' do
    conversation.update!(assignee: dona)
    AccountUser.find_by(account: account, user: dona).update!(auto_offline: false)
    OnlineStatusTracker.set_status(account.id, dona.id, 'online')
    admin = create(:user, account: account, role: :administrator)

    expect([dona, colega, admin].map { |user| tocou_para?(user) }).to all(be(true))
  end

  it 'sem dona: a regra de hoje, os online da caixa' do
    no_painel(colega)

    expect(tocou_para?(colega)).to be(true)
    expect(tocou_para?(dona)).to be(false)
  end
end
