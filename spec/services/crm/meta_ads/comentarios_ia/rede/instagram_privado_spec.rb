require 'rails_helper'

# #3306: o primeiro privado do Instagram pelo caminho inteiro (Rede, Mensagem e InstagramPrivateReply), com a Meta simulada só
# na borda. O link longo é o caso em que não há saída sem botão: por extenso, ele não cabe em 1000 bytes.
RSpec.describe Crm::MetaAds::ComentariosIa::Rede::Instagram do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_instagram, account: account) }
  let(:care) do
    create(:crm_meta_ads_comment_care, account: account, target_id: '1790', message: 'Aqui está!',
                                       button: { 'title' => 'Ver', 'url' => "https://loja.com/#{'a' * 1200}" })
  end
  let(:comentario) do
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: channel.inbox.id, post_id: '1790', comment_id: 'c-1', from_id: 'ig-1',
      from_name: 'carla', text: 'Quero', created_time: 1.minute.ago
    )
  end
  let(:cliente) { instance_double(Instagram::CommentsClient) }
  let(:resposta) { Instagram::CommentsClient::Result }
  let(:aceita) { resposta.new(ok: true, http_code: 200, data: { 'message_id' => 'mid-1', 'recipient_id' => 'igsid-1' }) }
  let(:recusa) { resposta.new(ok: false, http_code: 400, data: nil, error_code: 100) }

  before { allow(Instagram::CommentsClient).to receive(:new).and_return(cliente) }

  def privado
    described_class.new(channel.inbox, comentario).privado(care)
  end

  it 'link longo e a Meta aceita o botão: sai com ele', :aggregate_failures do
    allow(cliente).to receive(:private_reply).and_return(aceita)

    envio = privado

    expect(envio.ok).to be(true)
    expect(envio.conversation.messages.outgoing.sole.content).to include('Aqui está!', '[Ver](https://loja.com/')
    expect(cliente).to have_received(:private_reply).once
  end

  it 'link longo e a Meta recusa o botão: vale a recusa, sem segunda chamada, e o comentário aceita outra resposta', :aggregate_failures do
    allow(cliente).to receive(:private_reply).and_return(recusa)

    expect(privado).to have_attributes(ok: false, talvez_entregue: false, codigo: 100)

    expect(cliente).to have_received(:private_reply).once
    expect(Crm::MetaAdsCommentAction.where(action: 'private_reply')).to be_empty
  end

  it 'link que cabe e a Meta recusa o botão: sai o mesmo texto, com o endereço' do
    care.update!(button: { 'title' => 'Ver', 'url' => 'https://loja.com/guia' })
    allow(cliente).to receive(:private_reply).and_return(recusa, aceita)

    expect(privado.conversation.messages.outgoing.sole.content).to eq("Aqui está!\n\nVer: https://loja.com/guia")
  end
end
