require 'rails_helper'

# #3306: quem decide, na hora em que a mensagem é gravada, se ela é do caminho de "só para quem segue". O que acontece com ela
# está no toque_spec.
RSpec.describe Crm::MetaAdsCommentReplyListener do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, additional_attributes: { 'meta_ads_comment' => { 'care_id' => 1 } }) }
  let(:toque) { Crm::MetaAds::ComentariosIa::Toque }

  before do
    account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    allow(toque).to receive(:resposta!)
  end

  def chega(conversa = conversation, tipo: :incoming)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: tipo, content: 'Quero sim!')
  end

  it 'corre antes do robô da caixa e de tudo o que vai para a fila' do
    expect(SyncDispatcher.new.listeners.first).to be(described_class.instance)
  end

  it 'só a mensagem recebida, na conversa de um comentário, com a flag', :aggregate_failures do
    recebida = chega
    chega(tipo: :outgoing)
    chega(create(:conversation, account: account, inbox: inbox))
    account.disable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
    chega(conversation.reload)

    expect(toque).to have_received(:resposta!).once.with(recebida)
  end

  it 'um erro não derruba a mensagem recebida: vai ao rastreador' do
    allow(toque).to receive(:resposta!).and_raise(ActiveRecord::ConnectionTimeoutError)
    rastreador = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)

    expect(chega).to be_persisted
    expect(rastreador).to have_received(:capture_exception)
  end
end
