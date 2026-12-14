require 'rails_helper'

# #3748 (D1): na caixa oficial com o WhatsApp Híbrido não há conector; o painel cria o contato, a conversa e a linha da
# ligação pelo caminho da caixa oficial, e escreve o fim que ninguém atendeu.
describe Waha::Ligacoes::LinhaDoHibrido do
  let(:canal) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false,
                              provider_config: { 'api_key' => 'k', 'phone_number_id' => 'p', 'c2y_calls' => true })
  end
  let(:inbox) { canal.inbox }
  let(:account) { canal.account }
  let(:telefone) { '5511987650001' }

  before do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511900000001', status: 'connected')
    WhatsappHybrid::Config.forget_inbox(inbox.id)
    account.update!(locale: 'pt_BR')
    account.enable_features!('ligacoes_no_painel')
    allow(ActionCable.server).to receive(:broadcast)
    allow(Waha::Ligacoes::Ia::Decisao).to receive(:new).and_return(instance_double(Waha::Ligacoes::Ia::Decisao, agendar: nil))
  end

  def processar(status, extra = {})
    evento = { 'id' => 'C1', 'from' => "#{telefone}@c.us", 'isVideo' => false, 'isGroup' => false, 'status' => status }.merge(extra)
    Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform
  end

  def linhas
    inbox.messages.where(message_type: :activity).select { |m| m.content_attributes.to_h.dig('waha_call_summary', 'call_id') == 'C1' }
  end

  it 'no toque, cria o contato, a conversa e a linha da caixa oficial, e a ligação toca nela' do
    call = processar('ringing')

    contact_inbox = inbox.contact_inboxes.find_by(source_id: telefone)
    expect(contact_inbox.contact.phone_number).to eq("+#{telefone}")
    expect(linhas.size).to eq(1)
    expect(linhas.first).to have_attributes(content: 'Ligação de voz recebida', conversation: call.conversation)
    expect(call).to have_attributes(status: 'ringing', message: linhas.first, contact: contact_inbox.contact)
    expect(call.conversation.contact_inbox).to eq(contact_inbox)
  end

  it 'usa a conversa aberta do cliente, a mesma das mensagens, e o toque repetido não cria outra linha' do
    contato = create(:contact, account: account, phone_number: "+#{telefone}")
    contact_inbox = create(:contact_inbox, contact: contato, inbox: inbox, source_id: telefone)
    conversa = create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: contact_inbox)

    call = processar('ringing')
    described_class.criar!(inbox, 'C1', "#{telefone}@c.us")

    expect(call.conversation).to eq(conversa)
    expect(linhas.size).to eq(1)
    expect(account.contacts.where(phone_number: "+#{telefone}").count).to eq(1)
  end

  describe 'quem liga escondendo o telefone (@lid)' do
    let(:client) { instance_double(Waha::Client) }

    before { allow(Waha::Client).to receive(:new).and_return(client) }

    it 'pergunta o telefone à sessão do Híbrido' do
      allow(client).to receive(:phone_of_lid).and_return({ 'lid' => '123456789012345@lid', 'pn' => "#{telefone}@c.us" })

      call = processar('ringing', 'from' => '123456789012345@lid')

      expect(client).to have_received(:phone_of_lid)
        .with(session: 'hybrid-5511900000001', lid: '123456789012345@lid', timeout: described_class::PRAZO_DO_LID, max_retries: 0)
      expect(call.contact.phone_number).to eq("+#{telefone}")
    end

    it 'sem o telefone, nada é criado e a ligação toca só no celular' do
      allow(client).to receive(:phone_of_lid).and_return({ 'lid' => '123456789012345@lid', 'pn' => nil })

      expect(processar('ringing', 'from' => '123456789012345@lid')).to be_nil
      expect(Call.count).to eq(0)
      expect(inbox.contact_inboxes.count).to eq(0)
    end

    it 'o motor sem resposta também: toca só no celular' do
      allow(client).to receive(:phone_of_lid).and_raise(Waha::Client::Timeout, 'x')

      expect(processar('ringing', 'from' => '123456789012345@lid')).to be_nil
      expect(Call.count).to eq(0)
    end
  end

  describe 'o fim sem ninguém atender' do
    before { processar('ringing') }

    it 'a linha diz perdida' do
      processar('no_answer', 'reason' => 'caller_cancelled')

      expect(linhas.first.reload.content).to eq('Ligação de voz perdida')
      expect(linhas.first.content_attributes['waha_call_summary']).to include('outcome' => 'missed')
    end

    it 'e recusada quando foi recusada' do
      processar('rejected', 'reason' => 'rejected_elsewhere')

      expect(linhas.first.reload.content).to eq('Ligação de voz recusada')
    end

    it 'recusada no painel, antes de o motor avisar o fim' do
      agente = create(:user, account: account, role: :agent)
      motor = instance_double(Waha::Ligacoes::Motor, recusar: {})
      Waha::Ligacoes::Atendimento.new(call: Call.waha.last, agent: agente, motor: motor).recusar

      expect(linhas.first.reload.content).to eq('Ligação de voz recusada')
    end

    it 'atendida no celular da empresa' do
      processar('completed', 'reason' => 'accepted_elsewhere')

      expect(linhas.first.reload.content_attributes['waha_call_summary']).to include('outcome' => 'accepted', 'no_celular' => true)
    end
  end

  it 'o fim que chega antes do toque não toca, mas a conversa mostra a ligação perdida' do
    processar('no_answer', 'reason' => 'caller_cancelled')

    expect(processar('ringing')).to be_nil
    expect(Call.count).to eq(0)
    expect(linhas.size).to eq(1)
    expect(linhas.first.content).to eq('Ligação de voz perdida')
  end

  it 'de contato bloqueado, nada chega ao painel' do
    create(:contact_inbox, inbox: inbox, source_id: telefone,
                           contact: create(:contact, account: account, phone_number: "+#{telefone}", blocked: true))

    expect(processar('ringing')).to be_nil
    expect(Call.count).to eq(0)
    expect(linhas).to be_empty
  end

  it 'a caixa WAHA comum segue esperando a linha do conector' do
    waha = create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
    evento = { 'id' => 'C2', 'from' => "#{telefone}@c.us", 'isVideo' => false, 'isGroup' => false, 'status' => 'ringing' }

    expect(Waha::Ligacoes::Status.new(inbox: waha.inbox, evento: evento).perform).to eq(:espera)
    expect(waha.inbox.contact_inboxes.count).to eq(0)
  end
end
