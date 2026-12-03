require 'rails_helper'

# #3330 — contato novo de caixa WAHA nunca nasce com o código interno do WhatsApp no nome.
describe Waha::NomeNaCriacao do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:waha) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }
  let(:api) { create(:channel_api, account: account, additional_attributes: {}).inbox }

  def criar(inbox, atributos)
    ContactInboxWithContactBuilder.new(source_id: SecureRandom.uuid, inbox: inbox, contact_attributes: atributos).perform.contact
  end

  def do_numero(nome)
    { name: nome, phone_number: '+5511900000001',
      custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000001@c.us', 'waha_whatsapp_jid' => '5511900000001@c.us' } }
  end

  ['5511900000001@c.us', '5511900000001@s.whatsapp.net', '5511900000001', ' ', nil].each do |nome|
    it "nome #{nome.inspect} vira o telefone formatado" do
      expect(criar(waha, do_numero(nome)).name).to eq('+55 11 90000-0001')
    end
  end

  it 'guarda o nome da agenda ou do perfil que o conector mandou, como antes' do
    expect(criar(waha, do_numero('Maria  Souza')).name).to eq('Maria  Souza')
  end

  it 'código de telefone sem o telefone nos dados ainda vira o telefone' do
    expect(criar(waha, { name: '5511900000001@c.us' }).name).to eq('+55 11 90000-0001')
  end

  it '@lid sem telefone vira o texto neutro; com telefone, o telefone' do
    sem = criar(waha, { name: '111222333@lid', identifier: '111222333@lid', custom_attributes: { 'waha_whatsapp_lid' => '111222333@lid' } })
    com = criar(waha, { name: '444555666@lid', phone_number: '+5511900000002', custom_attributes: { 'waha_whatsapp_lid' => '444555666@lid' } })

    expect(sem.name).to eq('Contato do WhatsApp')
    expect(com.name).to eq('+55 11 90000-0002')
  end

  it 'não mexe no nome do grupo nem do contato que já existe' do
    existente = create(:contact, account: account, name: 'Nome da Equipe', phone_number: '+5511900000001')

    expect(criar(waha, { name: 'Família (Grupo)', identifier: '1203@g.us' }).name).to eq('Família (Grupo)')
    expect(criar(waha, do_numero('5511900000001@c.us'))).to eq(existente)
    expect(existente.reload.name).to eq('Nome da Equipe')
  end

  it 'caixa API comum segue como antes' do
    expect(criar(api, do_numero('5511900000001@c.us')).name).to eq('5511900000001@c.us')
  end

  describe 'contato antigo com o código no nome que volta por esta caixa' do
    let!(:antigo) { create(:contact, account: account, name: '5511900000001@c.us', phone_number: '+5511900000001') }

    it 'recebe o nome que o conector mandou' do
      expect(criar(waha, do_numero('Maria Souza'))).to eq(antigo)
      expect(antigo.reload.name).to eq('Maria Souza')
    end

    it 'sem nome do conector, recebe o telefone formatado' do
      expect(criar(waha, do_numero('5511900000001@c.us'))).to eq(antigo)
      expect(antigo.reload.name).to eq('+55 11 90000-0001')
    end

    it 'achado pelo @lid, sem telefone, recebe o nome do conector ou o texto neutro' do
      so_lid = { identifier: '111222333@lid', custom_attributes: { 'waha_whatsapp_lid' => '111222333@lid' } }
      antigo.update!(name: '111222333@lid', phone_number: nil, identifier: '111222333@lid')

      expect { criar(waha, so_lid.merge(name: '111222333@lid')) }.to change { antigo.reload.name }.to('Contato do WhatsApp')
      expect { criar(waha, so_lid.merge(name: 'Maria Souza')) }.to change { antigo.reload.name }.to('Maria Souza')
    end

    it 'nome escrito por pessoa no meio do caminho fica' do
      allow(Waha::NomeAutomatico).to receive(:automatico?).and_wrap_original do |original, nome, contato|
        original.call(nome, contato).tap { Contact.find(antigo.id).update!(name: 'Dona Maria') if antigo.reload.name.end_with?('@c.us') }
      end

      criar(waha, do_numero('Maria Souza'))

      expect(antigo.reload.name).to eq('Dona Maria')
    end

    it 'com outro campo inválido, fica com o nome que tinha e a conversa segue' do
      antigo.update_columns(email: 'sem-arroba') # rubocop:disable Rails/SkipsModelValidations

      expect(criar(waha, do_numero('Maria Souza'))).to eq(antigo)
      expect(antigo.reload.name).to eq('5511900000001@c.us')
      expect(antigo.contact_inboxes.sole.inbox).to eq(waha)
    end

    it 'por outra caixa, não muda' do
      expect(criar(api, do_numero('Maria Souza'))).to eq(antigo)
      expect(antigo.reload.name).to eq('5511900000001@c.us')
    end
  end
end
