require 'rails_helper'

RSpec.describe Instagram::FotoDaPessoaJob do
  let(:url) { 'https://example.com/ana.png' }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('example.com').and_return(['93.184.216.34'])
    stub_request(:get, url).to_return(status: 200, body: Rails.root.join('spec/assets/avatar.png').read, headers: { 'Content-Type' => 'image/png' })
  end

  it 'põe a foto em quem não tem' do
    contact = create(:contact)

    described_class.perform_now(contact, url)

    expect(contact.reload.avatar).to be_attached
  end

  it 'não troca a que a equipe pôs enquanto o job esperava', :aggregate_failures do
    contact = create(:contact, :with_avatar)

    expect { described_class.perform_now(contact, url) }.not_to(change { contact.reload.avatar.blob.id })
    expect(WebMock).not_to have_requested(:get, url)
  end

  it 'não troca a que a equipe pôs enquanto o arquivo baixava', :aggregate_failures do
    contact = create(:contact)
    foto = Rails.root.join('spec/assets/avatar.png')
    stub_request(:get, url).to_return do
      Contact.find(contact.id).avatar.attach(io: foto.open, filename: 'da-equipe.png', content_type: 'image/png')
      { status: 200, body: foto.read, headers: { 'Content-Type' => 'image/png' } }
    end

    described_class.perform_now(contact, url)

    expect(contact.reload.avatar.filename.to_s).to eq('da-equipe.png')
    expect(ActiveStorage::Attachment.where(record: contact, name: 'avatar').count).to eq(1)
  end

  it 'com o contato apagado enquanto o arquivo baixava, termina sem erro' do
    contact = create(:contact)
    stub_request(:get, url).to_return do
      Contact.find(contact.id).destroy!
      { status: 200, body: Rails.root.join('spec/assets/avatar.png').read, headers: { 'Content-Type' => 'image/png' } }
    end

    expect { described_class.perform_now(contact, url) }.not_to raise_error
  end

  it 'tenta de novo o mesmo endereço quando o download tinha falhado' do
    contact = create(:contact, additional_attributes: { 'avatar_url_hash' => Digest::SHA256.hexdigest(url) })

    described_class.perform_now(contact, url)

    expect(contact.reload.avatar).to be_attached
  end
end
