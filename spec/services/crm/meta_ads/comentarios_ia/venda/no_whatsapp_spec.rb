require 'rails_helper'

# #4010: o aviso da venda no WhatsApp da equipe. Nenhum envio real: o motor é dublado e a Meta, bloqueada pelo WebMock.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp do
  include_context 'with a venda na conversa'

  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account, name: 'Mari')) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'quero sim!') }
  let(:dados) { { 'caso' => 'wants', 'conversation_id' => conversation.id } }
  let(:da_dona) { conversa_pelo_celular(account, '5511987654321') }
  let(:motor) { instance_double(Waha::Client) }

  around { |example| I18n.with_locale(:pt_BR) { with_modified_env(FRONTEND_URL: 'https://painel.example') { example.run } } }

  before do
    message
    Crm::MetaAdsSaleAlert.create!(account: account, user: user, phone: '+5511987654321')
    allow(Waha::Config).to receive(:enabled?).and_return(true)
    allow(Waha::Client).to receive(:new).and_return(motor)
    allow(motor).to receive_messages(check_contact_exists: { 'numberExists' => true, 'chatId' => '551187654321@c.us' }, new_message_id: 'id-1',
                                     send_text: { 'id' => 'id-1' })
    allow(motor).to receive(:get_session) { |session| { 'status' => 'WORKING', 'me' => { 'id' => "#{session}@c.us" } } }
  end

  def pelo_celular(session)
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => session }).inbox
  end

  def oficial(status: 'APPROVED')
    corpo = Whatsapp::Templates::Finalidades.pronto(:aviso_do_direct).corpo.deep_stringify_keys
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511988887777', sync_templates: false,
                              validate_provider_config: false, message_templates: [corpo.merge('status' => status)]).inbox
  end

  def meta(status: 200, body: { messages: [{ id: 'wamid.1' }] })
    stub_request(:post, ->(uri) { uri.host == 'graph.facebook.com' && uri.path.end_with?('/messages') })
      .to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def avisar = described_class.new(account, dados).avisar(user)

  it 'sai pelo número conectado, mesmo havendo o oficial, sem criar contato nem conversa, e deixa a marca', :aggregate_failures do
    oficial
    pelo_celular('5511999990000')
    da_meta = meta

    expect { expect(avisar).to eq(1) }.not_to(change { [Contact.count, Conversation.count, Message.count] })

    texto = "Alguém quer comprar no seu Instagram.\nToque para responder: https://painel.example/app/accounts/#{account.id}/conversations/#{conversation.display_id}"
    expect(motor).to have_received(:send_text).with(session: '5511999990000', chat_id: '551187654321@c.us', text: texto, id: 'id-1')
    expect(da_meta).not_to have_been_made
    expect(Crm::AvisoNoWhatsapp::Marca.de(da_dona)).to contain_exactly(a_hash_including(dados))
  end

  # Quem recebe digitou o número sem conferir: um dígito errado leva o aviso a um desconhecido.
  %w[wants price direct_stopped].each do |caso|
    it "#{caso}: nada do que sai, no celular e no oficial, diz quem é o cliente", :aggregate_failures do
      conversation.contact.update!(phone_number: '+5511911112222')
      dados.merge!('caso' => caso, 'inbox_id' => inbox.id)
      aviso = Crm::AvisoNoWhatsapp::Aviso.new(account, dados)
      modelo = Whatsapp::Templates::Finalidades.pronto(:aviso_do_direct).corpo.to_json
      saem = [aviso.mensagem, Crm::AvisoNoWhatsapp::Modelo.preenchido(oficial, aviso).to_json, modelo]

      do_cliente = ['Mari', 'quero sim', '911112222', '91111-2222']
      expect(do_cliente.select { |dado| saem.join(' ').include?(dado) }).to be_empty
      expect(saem.first).to include('Instagram').or include('Direct')
    end
  end

  it 'falhou com certeza: tenta o outro número da conta', :aggregate_failures do
    pelo_celular('5511999990000')
    pelo_celular('5511999991111')
    allow(motor).to receive(:send_text).with(hash_including(session: '5511999990000')).and_raise(Waha::Client::Error, 'fora')

    expect(avisar).to eq(1)
    expect(motor).to have_received(:send_text).with(hash_including(session: '5511999991111'))
  end

  it 'envio incerto não conta, não se repete por outro número, e deixa a marca', :aggregate_failures do
    pelo_celular('5511999990000')
    pelo_celular('5511999991111')
    allow(motor).to receive(:send_text).and_raise(Waha::Client::Timeout, 'sem resposta')

    expect(avisar).to eq(0)
    expect(motor).to have_received(:send_text).once
    expect(Crm::AvisoNoWhatsapp::Marca.de(da_dona)).to contain_exactly(a_hash_including(dados))
  end

  it 'telefone sem WhatsApp ou de uma caixa da própria empresa: nada sai e ninguém é marcado', :aggregate_failures do
    pelo_celular('5511999990000')
    allow(motor).to receive(:check_contact_exists).and_return({ 'numberExists' => false })
    expect(avisar).to eq(0)

    allow(motor).to receive(:check_contact_exists).and_return({ 'numberExists' => true, 'chatId' => 'x@c.us' })
    pelo_celular('551187654321')
    expect(avisar).to eq(0)
    expect(motor).not_to have_received(:send_text)
    expect(Crm::AvisoNoWhatsapp::Marca.de(da_dona)).to eq([])
  end

  it 'pelo oficial, manda o modelo aprovado, com a frase e o botão da conversa', :aggregate_failures do
    oficial
    pedido = meta

    expect(avisar).to eq(1)
    expect(pedido.with do |req|
      template = JSON.parse(req.body)['template']
      corpo, botao = template['components']
      template['name'] == 'aviso_do_direct_v1' && corpo['parameters'].pluck('text') == ['Alguém quer comprar no seu Instagram'] &&
        botao.slice('type', 'sub_type', 'index') == { 'type' => 'button', 'sub_type' => 'url', 'index' => '0' } &&
        botao['parameters'].pluck('text') == ["#{account.id}/conversations/#{conversation.display_id}"]
    end).to have_been_made.once
  end

  it 'o mesmo telefone em dois usuários recebe uma vez, também depois de um envio incerto, e o motor é perguntado uma vez', :aggregate_failures do
    pelo_celular('5511999990000')
    outro = create(:user, account: account)
    Crm::MetaAdsSaleAlert.create!(account: account, user: outro, phone: '+5511987654321')
    allow(motor).to receive(:send_text).and_raise(Waha::Client::Timeout, 'sem resposta')
    aviso = described_class.new(account, dados)

    expect([user, outro].sum { |pessoa| aviso.avisar(pessoa) }).to eq(0)
    expect(motor).to have_received(:send_text).once
    expect(motor).to have_received(:get_session).once
  end

  it 'com a conversa apagada, nada sai' do
    pelo_celular('5511999990000')
    dados['conversation_id'] = 0

    expect(avisar).to eq(0)
    expect(motor).not_to have_received(:send_text)
  end

  it 'o oficial conectado depois de ela deixar o telefone: pede o modelo para o próximo aviso' do
    novo = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511988887777', sync_templates: false,
                                     validate_provider_config: false).inbox

    expect { avisar }.to have_enqueued_job(Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob).with(account.id, novo.id)
  end

  it 'com o modelo em análise, ou sem número nenhum, nada sai', :aggregate_failures do
    expect(avisar).to eq(0)
    oficial(status: 'PENDING')
    pedido = meta

    expect(avisar).to eq(0)
    expect(pedido).not_to have_been_made
  end

  it 'sem telefone, ou com a venda desligada na conta, nem procura de onde mandar', :aggregate_failures do
    pelo_celular('5511999990000')
    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    expect(avisar).to eq(0)

    account.enable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    Crm::MetaAdsSaleAlert.find_by(user: user).update!(phone: nil)
    expect(avisar).to eq(0)
    expect(motor).not_to have_received(:get_session)
  end
end
