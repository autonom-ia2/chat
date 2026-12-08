require 'rails_helper'

RSpec.describe Crm::MetaAds::ComentariosIa::MandarPrivadoJob do
  let(:dados) do
    { 'network' => 'instagram', 'account_id' => 1, 'inbox_id' => 2, 'post_id' => '1790', 'ad_id' => nil, 'comment_id' => 'c-1',
      'created_time' => 1.hour.ago.iso8601 }
  end
  let(:servico) { instance_double(Crm::MetaAds::ComentariosIa::CuidarPeloDono, call: nil) }

  it 'manda o comentário para o envio do dono, sem passar pela IA que decide' do
    allow(Crm::MetaAds::ComentariosIa::CuidarPeloDono).to receive(:new).and_return(servico)

    described_class.perform_now(dados, 55)

    expect(Crm::MetaAds::ComentariosIa::CuidarPeloDono)
      .to have_received(:new).with(have_attributes(comment_id: 'c-1', network: 'instagram', post_id: '1790', inbox_id: 2), care_id: 55)
    expect(servico).to have_received(:call)
  end

  it 'a Meta que não responde: tenta de novo e, esgotado, marca o pedido como acabado e avisa no log, sem o texto' do
    allow(Crm::MetaAds::ComentariosIa::CuidarPeloDono).to receive(:new).and_return(servico)
    allow(servico).to receive(:call).and_raise(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)
    allow(Rails.logger).to receive(:warn)
    conta = create(:account)

    perform_enqueued_jobs { described_class.perform_later(dados.merge('account_id' => conta.id), 55) }

    expect(Crm::MetaAdsCommentAction.where(account: conta, comment_id: 'c-1', action: 'owner_private_tried', actor: 'ai')).to exist
    expect(Rails.logger).to have_received(:warn).with(a_string_including('comment=c-1').and(a_string_including('Indisponivel')))
  end
end
