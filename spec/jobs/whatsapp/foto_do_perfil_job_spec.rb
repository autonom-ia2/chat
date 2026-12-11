require 'rails_helper'

# #3677 — a foto do perfil só fica registrada depois de baixada: a que falhou é tentada de novo na próxima busca.
describe Whatsapp::FotoDoPerfilJob do
  let(:contact) { create(:contact, phone_number: '+5511900000001') }
  let(:url) { 'https://pps.whatsapp.net/v/t61/123_n.jpg?oh=a' }

  it 'baixou: registra a foto' do
    allow(Avatar::AvatarFromUrlJob).to receive(:perform_now) do |contato, _url|
      contato.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
    end

    described_class.perform_now(contact, url)

    expect(Whatsapp::PerfilDoContato.mesma_foto?(contact.reload, url)).to be(true)
  end

  it 'não baixou (falha ou limite de 1 minuto): não registra, e o mesmo endereço pode ser baixado na próxima' do
    allow(Avatar::AvatarFromUrlJob).to receive(:perform_now) do |contato, _url|
      contato.update_columns(additional_attributes: { 'avatar_url_hash' => 'x' }) # rubocop:disable Rails/SkipsModelValidations
    end

    described_class.perform_now(contact, url)

    expect(contact.reload.additional_attributes.keys).not_to include(Whatsapp::PerfilDoContato::FOTO, 'avatar_url_hash')
  end
end
