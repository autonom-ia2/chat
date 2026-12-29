require 'rails_helper'

# #3330 — o nome automático dá lugar ao que o WhatsApp informa mais tarde; nome escrito por pessoa, nunca.
describe Waha::NomeDoContato do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:inbox) { channel.inbox }
  let(:atributos) do
    { 'waha_whatsapp_chat_id' => '111222333@lid', 'waha_whatsapp_jid' => '551100000001@c.us', 'waha_whatsapp_lid' => '111222333@lid' }
  end
  let(:contact) { create(:contact, account: account, name: '+55 11 90000-0001', phone_number: '+5511900000001', custom_attributes: atributos) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:client) { instance_double(Waha::Client) }

  def limpar_redis
    Redis::Alfred.scan_each(match: 'waha:nome_do_contato:*') { |chave| Redis::Alfred.delete(chave) }
  end

  def no_motor(resposta)
    allow(client).to receive(:contact).and_return(resposta)
  end

  def buscar
    described_class.new(contact: contact, inbox: inbox, client: client).perform
  end

  before { limpar_redis }
  after { limpar_redis }

  describe 'gatilho' do
    def mensagem(**)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, **)
    end

    it 'mensagem do cliente com nome automático agenda uma busca, uma vez por hora' do
      expect { 2.times { mensagem } }.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id).once
      expect(Redis::Alfred.ttl("waha:nome_do_contato:#{contact.id}")).to be_within(60).of(1.hour.to_i)
    end

    it 'conversa que a equipe começa, pelo painel ou pelo celular, agenda o contato dela, uma vez por hora' do
      equipe = { message_type: :outgoing, sender: create(:user, account: account) }

      expect do
        mensagem(**equipe, content_attributes: { external_echo: true })
        mensagem(**equipe)
      end.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id).once
      expect(Redis::Alfred.ttl("waha:nome_do_contato:equipe:#{contact.id}")).to be_within(60).of(1.hour.to_i)
    end

    it 'a busca da equipe que não achou nome não gasta a da resposta do cliente' do
      allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(client)
      no_motor('pushname' => '')
      perform_enqueued_jobs(only: Waha::NomeDoContatoJob) { mensagem(message_type: :outgoing, sender: create(:user, account: account)) }

      expect { 2.times { mensagem } }.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id).once
    end

    it 'mensagem do celular gravada como nota pelo conector também agenda' do
      expect { mensagem(message_type: :outgoing, private: true, content_attributes: { external_echo: true }) }
        .to have_enqueued_job(Waha::NomeDoContatoJob)
    end

    it 'conversa já aberta, com o código no nome: a mensagem da equipe pelo celular já traz o nome, sem o cliente responder' do
      contact.update!(name: '5511900000001@c.us')
      conversation
      allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(client)
      no_motor('name' => 'Maria da Agenda')

      expect do
        perform_enqueued_jobs(only: Waha::NomeDoContatoJob) do
          mensagem(message_type: :outgoing, sender: create(:user, account: account), content_attributes: { external_echo: true })
        end
      end.not_to change(Conversation, :count)
      expect(contact.reload.name).to eq('Maria da Agenda')
    end

    it 'nome escrito por pessoa, histórico importado, envio automático, nota e aviso do sistema não agendam' do
      expect do
        [:incoming, :outgoing].each { |tipo| mensagem(message_type: tipo, content_attributes: { history_import: true }) }
        %w[campaign_id whatsapp_api_campaign_id].each { |marca| mensagem(message_type: :outgoing, additional_attributes: { marca => 1 }) }
        mensagem(message_type: :outgoing, content_attributes: { crm_follow_up_id: 1 })
        mensagem(message_type: :outgoing, private: true)
        mensagem(message_type: :activity)
        contact.update!(name: 'Maria', additional_attributes: { Whatsapp::NomeTrocado::ESCRITO => { 'perfil' => 'Mari' } })
        mensagem
        mensagem(message_type: :outgoing)
      end.not_to have_enqueued_job(Waha::NomeDoContatoJob)
    end

    it 'nome que veio do WhatsApp: a mensagem do cliente agenda uma busca por dia; a da equipe, não' do
      contact.update!(name: 'Mari', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Mari' })

      expect do
        2.times { mensagem }
        mensagem(message_type: :outgoing, sender: create(:user, account: account))
      end.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id).once
      expect(Redis::Alfred.ttl("waha:nome_do_contato:#{contact.id}")).to be_within(60).of(1.day.to_i)
    end

    it 'contato de antes do registro: a mensagem do cliente agenda uma busca, para registrar o perfil' do
      contact.update!(name: 'Maria')

      expect { mensagem }.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id)
    end

    it 'contato antigo com nome diferente do perfil: a mensagem do cliente agenda, até o nome vir da agenda uma vez (#4260)' do
      registro = { Whatsapp::PerfilDoContato::NOME => 'Mari' }
      contact.update!(name: 'Dona Maria', additional_attributes: registro)
      expect { mensagem }.to have_enqueued_job(Waha::NomeDoContatoJob).with(contact.id, inbox.id)

      limpar_redis
      contact.update!(additional_attributes: registro.merge(Whatsapp::NomeTrocado::AGENDA_USADA => true))
      expect { mensagem }.not_to have_enqueued_job(Waha::NomeDoContatoJob)
    end

    it 'outras caixas não agendam' do
      channel.update!(additional_attributes: {})

      expect { mensagem }.not_to have_enqueued_job(Waha::NomeDoContatoJob)
    end

    it 'falha da fila não impede a mensagem' do
      allow(Waha::NomeDoContatoJob).to receive(:set).and_raise(Redis::CannotConnectError)

      expect { mensagem }.to change(Message, :count).by(1)
    end
  end

  describe '#perform' do
    it 'usa o nome da agenda, perguntando pelo número que o WhatsApp informou' do
      no_motor('name' => 'Maria da Agenda', 'pushname' => 'Mari')

      buscar

      expect(contact.reload.name).to eq('Maria da Agenda')
      expect(client).to have_received(:contact).with(session: 's1', chat_id: '551100000001@c.us', timeout: described_class::TIMEOUT)
    end

    it 'sem agenda, usa o nome do perfil' do
      no_motor('name' => '', 'pushname' => 'Mari')

      expect { buscar }.to change { contact.reload.name }.to('Mari')
    end

    it 'contato antigo com o código no nome também é corrigido, com o telefone se não houver nome' do
      contact.update!(name: '111222333@lid')
      no_motor('name' => nil, 'pushname' => nil)

      expect { buscar }.to change { contact.reload.name }.to('+55 11 90000-0001')
    end

    it 'sem nome novo, não grava nada' do
      no_motor('name' => '+5511900000001', 'pushname' => '')

      expect { buscar }.not_to(change { contact.reload.updated_at })
    end

    it 'quem só tem @lid é perguntado pelo @lid' do
      contact.update!(name: 'WhatsApp contact', phone_number: nil,
                      custom_attributes: { 'waha_whatsapp_chat_id' => '111222333@lid', 'waha_whatsapp_lid' => '111222333@lid' })
      no_motor('pushname' => 'Mari')

      buscar

      expect(client).to have_received(:contact).with(hash_including(chat_id: '111222333@lid'))
      expect(contact.reload.name).to eq('Mari')
    end

    it 'o nome automático registra o perfil' do
      no_motor('name' => 'Maria da Agenda', 'pushname' => 'Mari')

      buscar

      expect(contact.reload.additional_attributes[Whatsapp::PerfilDoContato::NOME]).to eq('Mari')
    end

    it 'o número mudou de dono: o nome que veio do WhatsApp passa a ser o do perfil novo, e a agenda não conta' do
      contact.update!(name: 'Mari', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Mari' })
      no_motor('name' => 'Mari', 'pushname' => 'Ana Souza')

      expect { buscar }.to change { contact.reload.name }.to('Ana Souza')
    end

    it 'contato de antes do registro, com o nome igual ao perfil: registra e acompanha a próxima troca' do
      contact.update!(name: 'Mari')
      no_motor('pushname' => 'Mari')
      buscar
      Redis::Alfred.delete('waha:nome_do_contato:ritmo:s1')
      no_motor('pushname' => 'Ana')

      expect { buscar }.to change { contact.reload.name }.from('Mari').to('Ana')
    end

    it 'contato de antes do registro, com outro nome: o nome fica' do
      contact.update!(name: 'Dona Maria')
      no_motor('pushname' => 'Mari')

      buscar

      expect(contact.reload.name).to eq('Dona Maria')
      expect(described_class.acompanha_o_perfil?(contact)).to be(false)
    end

    it 'nome escrito por pessoa enquanto o motor respondia não é trocado' do
      allow(client).to receive(:contact) do
        Contact.find(contact.id).update!(name: 'Dona Maria')
        { 'pushname' => 'Mari' }
      end

      buscar

      expect(contact.reload.name).to eq('Dona Maria')
    end

    it 'nome escrito por pessoa antes do job nem consulta o motor' do
      no_motor('pushname' => 'Mari')
      contact.update!(name: 'Dona Maria', additional_attributes: { Whatsapp::NomeTrocado::ESCRITO => { 'perfil' => 'Mari' } })

      buscar

      expect(client).not_to have_received(:contact)
    end

    describe 'outro celular da conta (#4260)' do
      let(:outra) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's2' }).inbox }
      let(:cliente_da_outra) { instance_double(Waha::Client) }

      before do
        contact.update!(name: 'Loja do Tonho')
        create(:contact_inbox, contact: contact, inbox: outra)
        conversation
        allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(cliente_da_outra)
        no_motor('name' => 'Marina Duarte', 'pushname' => 'Mari')
      end

      it 'que conhece a pessoa pelo mesmo nome: o da agenda entra' do
        allow(cliente_da_outra).to receive(:contact).and_return('name' => 'marina duarte')

        expect { buscar }.to change { contact.reload.name }.to('Marina Duarte')
      end

      it 'que a conhece por outro nome, ou não respondeu: o nome fica' do
        allow(cliente_da_outra).to receive(:contact).and_return('name' => 'Loja do Tonho')
        buscar
        limpar_redis
        allow(cliente_da_outra).to receive(:contact).and_raise(Waha::Client::Error.new('x', status: 422))
        buscar

        expect(contact.reload.name).to eq('Loja do Tonho')
      end

      it 'em que o contato nunca conversou também conta, se o conhece por outro nome; parado, não segura' do
        contact.contact_inboxes.find_by(inbox: outra).destroy!
        allow(cliente_da_outra).to receive(:contact).and_return('name' => 'Ana')
        buscar
        expect(contact.reload.name).to eq('Loja do Tonho')

        limpar_redis
        allow(cliente_da_outra).to receive(:contact).and_raise(Waha::Client::Error.new('x', status: 422))
        expect { buscar }.to change { contact.reload.name }.to('Marina Duarte')
      end

      it 'desconectado não é consultado, e o nome fica' do
        Waha::Conexao.create!(account: account, inbox: outra, conectada_em: 2.days.ago, caiu_em: 1.hour.ago)
        allow(cliente_da_outra).to receive(:contact)
        buscar

        expect(contact.reload.name).to eq('Loja do Tonho')
        expect(cliente_da_outra).not_to have_received(:contact)
      end

      it 'espera a vez da sessão dele' do
        Redis::Alfred.set('waha:nome_do_contato:ritmo:s2', 1)

        expect { buscar }.to(raise_error { |erro| expect(erro.class.name).to eq('Waha::NomeDoContato::SemVaga') })
      end
    end

    it 'uma consulta por vez em cada sessão' do
      no_motor('pushname' => '')

      buscar

      expect { buscar }.to(raise_error { |erro| expect(erro.class.name).to eq('Waha::NomeDoContato::SemVaga') })
      expect(client).to have_received(:contact).once
    end

    it 'a falha do motor não leva o telefone na mensagem do erro' do
      allow(client).to receive(:contact)
        .and_raise(Waha::Client::Error.new('WAHA GET /api/contacts?contactId=551100000001%40c.us -> 500', status: 500))

      expect { buscar }.to raise_error do |erro|
        expect(erro.class.name).to eq('Waha::NomeDoContato::SemResposta')
        expect(erro.message).to eq('Waha::Client::Error status=500')
        expect(erro.cause).to be_nil
      end
      expect(contact.reload.name).to eq('+55 11 90000-0001')
    end
  end
end
