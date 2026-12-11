require 'rails_helper'

# #3677 — a foto do contato da caixa WAHA acompanha o perfil do WhatsApp, pela sessão da própria caixa.
describe Waha::FotoDoContato do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Carlos', phone_number: '+5511900000001') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:client) { instance_double(Waha::Client) }
  let(:url) { 'https://pps.whatsapp.net/v/t61/123_n.jpg?oh=a&oe=1' }

  def limpar_redis
    Redis::Alfred.scan_each(match: 'whatsapp_hybrid:foto_do_contato:*') { |chave| Redis::Alfred.delete(chave) }
  end

  before { limpar_redis }
  after { limpar_redis }

  describe 'gatilho' do
    def recebida(**)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, **)
    end

    it 'mensagem recebida numa caixa WAHA agenda a busca, mesmo com foto e sem flag' do
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

      expect { recebida }.to have_enqueued_job(Waha::FotoDoContatoJob).with(contact.id, inbox.id)
    end

    it 'histórico importado, mensagem da equipe e contato tentado há pouco não agendam' do
      expect do
        recebida(content_attributes: { history_import: true })
        recebida(message_type: :outgoing, sender: create(:user, account: account))
      end.not_to have_enqueued_job(Waha::FotoDoContatoJob)

      Redis::Alfred.setex(described_class.chave_do_contato(contact.id), 1, 60)
      expect { recebida }.not_to have_enqueued_job(Waha::FotoDoContatoJob)
    end

    it 'outras caixas não agendam' do
      channel.update!(additional_attributes: {})

      expect { recebida }.not_to have_enqueued_job(Waha::FotoDoContatoJob)
    end
  end

  describe 'job' do
    before { allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(client) }

    it 'pergunta à sessão da caixa, pelo motor dela, e manda baixar a foto' do
      allow(client).to receive(:profile_picture).and_return({ 'profilePictureURL' => url })

      expect { Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id) }.to have_enqueued_job(Whatsapp::FotoDoPerfilJob).with(contact, url)
      expect(client).to have_received(:profile_picture).with(session: 's1', contact_id: '5511900000001@c.us', timeout: described_class::TIMEOUT)
      expect(Redis::Alfred.ttl(described_class.chave_do_contato(contact.id))).to be_within(60).of(described_class::INTERVALO.to_i)
    end

    it 'a mesma foto que o contato já tem não é baixada de novo' do
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      Whatsapp::PerfilDoContato.registrar_foto(contact, url)
      allow(client).to receive(:profile_picture).and_return({ 'profilePictureURL' => 'https://pps.whatsapp.net/v/t61/123_n.jpg?oh=b' })

      expect { Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id) }.not_to have_enqueued_job(Whatsapp::FotoDoPerfilJob)
    end

    it 'pergunta pelo endereço que o WhatsApp informou ao conector (sem o nono dígito)' do
      contact.update!(custom_attributes: { 'waha_whatsapp_jid' => '551100000001@c.us' })
      allow(client).to receive(:profile_picture).and_return({ 'profilePictureURL' => url })

      Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

      expect(client).to have_received(:profile_picture).with(hash_including(contact_id: '551100000001@c.us'))
    end

    context 'when WhatsApp shows no photo' do
      before do
        contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        contact.update!(custom_attributes: { 'waha_whatsapp_jid' => '551100000001@c.us' })
        Whatsapp::PerfilDoContato.registrar_foto(contact, url)
        allow(client).to receive(:profile_picture).and_return({ 'profilePictureURL' => nil })
      end

      it 'com o endereço do WhatsApp e a sessão funcionando, a foto que veio dele sai' do
        allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING' })

        Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

        expect(contact.reload.avatar).not_to be_attached
      end

      it 'com a sessão parada, a foto fica' do
        allow(client).to receive(:get_session).and_return({ 'status' => 'STOPPED' })

        Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

        expect(contact.reload.avatar).to be_attached
      end

      it 'foto que não veio da busca do WhatsApp fica, sem conferir a sessão' do
        contact.update!(additional_attributes: {})
        allow(client).to receive(:get_session)

        Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

        expect(contact.reload.avatar).to be_attached
        expect(client).not_to have_received(:get_session)
      end

      it 'perguntado só pelo telefone gravado, a foto fica e nem confere a sessão' do
        contact.update!(custom_attributes: {})
        allow(client).to receive(:get_session)

        Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

        expect(contact.reload.avatar).to be_attached
        expect(client).not_to have_received(:get_session)
      end
    end

    it 'erro do motor pausa a busca naquela sessão' do
      allow(client).to receive(:profile_picture).and_raise(Waha::Client::Error.new('motor', status: 502))

      Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

      expect(Redis::Alfred.exists?(described_class.chave_da_sessao('s1'))).to be(true)
      expect(Redis::Alfred.exists?(described_class.chave_do_contato(contact.id))).to be(false)
    end

    it 'caixa sem sessão, caixa que não é WAHA ou contato de outra conta: não consulta' do
      allow(client).to receive(:profile_picture)
      de_fora = create(:contact, phone_number: '+5511966665555')

      Waha::FotoDoContatoJob.perform_now(de_fora.id, inbox.id)
      Waha::FotoDoContatoJob.perform_now(contact.id, create(:channel_api, account: account).inbox.id)
      channel.update!(additional_attributes: { 'provider' => 'waha' })
      Waha::FotoDoContatoJob.perform_now(contact.id, inbox.id)

      expect(client).not_to have_received(:profile_picture)
    end
  end
end
