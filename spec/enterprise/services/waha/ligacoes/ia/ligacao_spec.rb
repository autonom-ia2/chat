require 'rails_helper'

# #3530 — o que foi dito na ligação é conteúdo da conversa: só quem vê a conversa recebe, como uma mensagem.
describe Waha::Ligacoes::Ia::Ligacao do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'in_progress')
  end
  let(:membro) { create(:user, account: account, role: :agent) }
  let(:de_fora) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  before do
    create(:inbox_member, user: membro, inbox: inbox)
    de_fora
    admin
    allow(ActionCable.server).to receive(:broadcast)
  end

  it 'a fala vai para quem vê a conversa, nunca para o canal da conta inteira' do
    described_class.new(call, criar_principal(account, nome: 'Bia'), 'chave-de-teste').fala('cliente', 'Quero cotar', 3)

    streams = []
    expect(ActionCable.server).to have_received(:broadcast).at_least(:once) { |stream, _payload| streams << stream }
    expect(streams).to contain_exactly(membro.pubsub_token, admin.pubsub_token)
    expect(call.reload.meta['falas_ao_vivo']).to eq([{ 'lado' => 'cliente', 'texto' => 'Quero cotar', 't' => 3 }])
  end
end
