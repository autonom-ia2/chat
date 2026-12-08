require 'rails_helper'

# #3489: a régua do botão "Mandar o privado do agente".
RSpec.describe Crm::MetaAds::ComentariosIa::PrivadoDoDono do
  let(:account) { create(:account) }
  let(:fonte) { instance_double(Crm::MetaAds::ComentariosIa::Fonte, redes: { 'facebook' => { inbox_id: nil, post_id: '1' } }) }
  let(:cuidado) { create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1790', status: 'on') }
  let(:regua) { described_class.new(account: account, cuidado: cuidado, fonte: fonte) }

  def linha(id = '1', network: 'instagram', momento: 1.day.ago)
    { id: id, network: network, momento: momento }
  end

  %w[unread skipped no_private kept not_caught waiting failed].each do |motivo|
    it "cabe quando o motivo é #{motivo}" do
      expect(regua.recusa(linha, motivo)).to be_nil
      expect(regua.pode?(linha, motivo)).to be(true)
    end
  end

  it 'a reclamação vai para a equipe, com urgência: o botão não cabe' do
    expect(regua.recusa(linha, 'complaint')).to eq('not_waiting')
  end

  it 'o privado que já saiu, ou pode ter saído, não cabe: confira no direct antes' do
    expect(regua.recusa(linha, 'already_sent')).to eq('already_sent')
    expect(regua.recusa(linha, 'unsure')).to eq('already_sent')
  end

  it 'mais de 7 dias, e comentário sem hora, não cabem: a Meta não aceita mais' do
    expect(regua.recusa(linha(momento: 8.days.ago), 'unread')).to eq('too_old')
    expect(regua.recusa(linha(momento: nil), 'unread')).to eq('too_old')
  end

  it 'cuidado pausado, desligado ou sem o modo privado não cabe' do
    cuidado.update!(status: 'paused')
    expect(regua.recusa(linha, 'unread')).to eq('not_on')
    expect(described_class.new(account: account, cuidado: nil, fonte: fonte).recusa(linha, 'unread')).to eq('not_on')

    cuidado.update!(status: 'on', modes: ['comment'])
    expect(regua.recusa(linha, 'unread')).to eq('no_private_mode')
  end

  it 'a rede que não libera o privado não cabe' do
    allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:privado_na_fonte?).and_return(false)

    expect(regua.recusa(linha, 'unread')).to eq('private_unavailable')
  end

  it 'diz se o privado do comentário já está reservado ou saiu (toque duplo, outro dono, o motor)' do
    expect(regua.em_andamento?(linha('9'))).to be(false)

    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '9', action: 'private_reply', actor: 'ai')

    expect(regua.em_andamento?(linha('9'))).to be(true)
  end

  it 'a reserva que ficou para trás (o worker caiu antes de chamar a Meta) não conta como envio em andamento' do
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '9', action: 'private_reply', actor: 'ai')
    Crm::MetaAdsCommentAction.where(comment_id: '9').update_all(at: 5.minutes.ago) # rubocop:disable Rails/SkipsModelValidations

    expect(regua.em_andamento?(linha('9'))).to be(false)
  end
end
