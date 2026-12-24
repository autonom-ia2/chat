require 'rails_helper'

# #4010: o aviso só sai se o interesse ainda vale.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::AvisarJob do
  let(:sale) { create(:crm_meta_ads_comment_care).then { |care| venda(care) } }

  before { allow(Crm::MetaAds::ComentariosIa::Venda::Avisar).to receive(:interesse).and_return(0) }

  def venda(care)
    conversation = create(:conversation, account: care.account)
    Crm::MetaAdsCommentSale.create!(account: care.account, care: care, conversation: conversation, wants_at: Time.current)
  end

  it 'avisa' do
    described_class.perform_now(sale.id, 'wants')

    expect(Crm::MetaAds::ComentariosIa::Venda::Avisar).to have_received(:interesse).with(sale, 'wants')
  end

  it 'disse não, já foi chamada ou o caso é outro: não avisa' do
    described_class.perform_now(sale.id, 'price')
    sale.update!(contacted_at: Time.current)
    described_class.perform_now(sale.id, 'wants')
    sale.update!(contacted_at: nil, wants_at: nil)
    described_class.perform_now(sale.id, 'wants')

    expect(Crm::MetaAds::ComentariosIa::Venda::Avisar).not_to have_received(:interesse)
  end
end
