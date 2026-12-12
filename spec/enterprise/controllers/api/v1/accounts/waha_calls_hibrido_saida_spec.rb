require 'rails_helper'

# #3748 PR 5: o atendente liga para o cliente pela caixa oficial com o WhatsApp Híbrido. A ligação sai pela sessão WAHA
# auxiliar do número (`hybrid-<número>`), como a da caixa WAHA comum, e só com a flag da saída na conta.
RSpec.describe 'Ligar pela caixa oficial com o Híbrido (#3748)', type: :request do
  let(:telefone) { '5511987650001' }
  let(:canal) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false,
                              provider_config: { 'api_key' => 'k', 'phone_number_id' => 'p', 'c2y_calls' => true })
  end
  let(:inbox) { canal.inbox }
  let(:account) { canal.account }
  let(:agent) do
    create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com')
  end
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Rita Dona', confirmed_at: Time.current) }
  let(:contato) { create(:contact, account: account, name: 'Carlos Pereira', phone_number: "+#{telefone}") }
  let(:contact_inbox) { create(:contact_inbox, contact: contato, inbox: inbox, source_id: telefone) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: contact_inbox) }
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, liga?: true, ligacao_pelo_ref: nil, endereco_do_numero: "#{telefone}@c.us",
                                           ligar: { 'id' => 'M1', 'status' => 'ringing', 'ref' => 'r1' },
                                           endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
  end
  let(:base) { "/api/v1/accounts/#{account.id}/waha_calls" }

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511900000001', status: 'connected')
    WhatsappHybrid::Config.forget_inbox(inbox.id)
    account.update!(locale: 'pt_BR')
    account.enable_features!('ligacoes_no_painel', 'ligar_pelo_hibrido')
    create(:inbox_member, user: agent, inbox: inbox)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(ActionCable.server).to receive(:broadcast)
  end

  def ligar(quem = agent)
    post base, params: { conversation_id: conversation.display_id, ref: 'r1' }, headers: quem.create_new_auth_token, as: :json
  end

  def destino(quem = agent)
    get "#{base}/destino", params: { conversation_id: conversation.display_id }, headers: quem.create_new_auth_token, as: :json
    response.parsed_body
  end

  it 'sem a flag da saída, a caixa híbrida só recebe: o botão não aparece e o pedido não chama o cliente' do
    account.disable_features!('ligar_pelo_hibrido')

    expect(destino).to eq('pode_ligar' => false)

    ligar

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'nao_ligou')
    expect(motor).not_to have_received(:ligar)
    expect(Call.count).to eq(0)
  end

  it 'com a flag, liga pelo endereço que o WhatsApp devolveu e escreve a linha na conversa da caixa oficial' do
    expect(destino).to include('pode_ligar' => true, 'inbox_id' => inbox.id)

    ligar

    expect(response).to have_http_status(:ok)
    expect(motor).to have_received(:endereco_do_numero).with(telefone)
    expect(motor).to have_received(:ligar).with(to: "#{telefone}@c.us", ref: 'r1')
    call = Call.last
    expect(call).to have_attributes(provider: 'waha', direction: 'outgoing', inbox_id: inbox.id, conversation_id: conversation.id,
                                    accepted_by_agent_id: agent.id)
    # A linha é atividade: não sai para o cliente pela Meta. O vínculo da caixa oficial (o telefone) não muda.
    expect(call.message).to have_attributes(message_type: 'activity', conversation_id: conversation.id)
    expect(contact_inbox.reload.source_id).to eq(telefone)
  end

  it 'depois de ligar, a conversa e as mensagens abrem com a linha levando a ligação feita' do
    ligar
    call = Call.last
    conversa = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}"

    get "#{conversa}/messages", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    linha = response.parsed_body['payload'].find { |mensagem| mensagem['id'] == call.message_id }
    expect(linha['call']).to include('id' => call.id, 'direction' => 'outgoing')
  end

  it 'o cliente recusou: o motor avisa pela sessão do Híbrido e a linha diz "recusada"' do
    ligar
    call = Call.last

    evento = { 'id' => 'M1', 'direction' => 'outgoing', 'status' => 'rejected', 'reason' => 'rejected_remote',
               'isVideo' => false, 'isGroup' => false }
    Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform

    expect(call.reload).to have_attributes(status: 'rejected', end_reason: 'rejected_remote')
    resumo = call.message.reload.content_attributes['waha_call_summary']
    expect(resumo).to include('outcome' => 'rejected', 'motivo' => 'recusada', 'direcao' => 'saida')
  end

  it 'o número atendido em outra caixa (a chave desta desligada): o botão não aparece' do
    Waha::Ligacoes::Caixa.gravar!(inbox) { |atributos| atributos.merge(Waha::Ligacoes::Caixa::CHAVE => false) }

    expect(destino).to eq('pode_ligar' => false)
  end

  it 'o Híbrido pausado pelo administrador: o botão some, como a chave, que não liga com ele pausado' do
    WhatsappHybrid::Connection.find_by(inbox_id: inbox.id).update!(paused_at: Time.current)

    expect(destino).to eq('pode_ligar' => false)
  end

  it 'quem não tem acesso à conversa não liga' do
    leitor = create(:user, account: account, role: :agent)

    expect(destino(leitor)).to eq('pode_ligar' => false)
  end

  describe 'Híbrido desconectado' do
    before do
      allow(motor).to receive(:endereco_do_numero).and_raise(Waha::Client::Error.new('x', status: 422))
      # O cliente escreveu agora: a janela de 24 horas da oficial está aberta.
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'oi')
    end

    it 'quem gerencia caixas recebe o caminho da página WhatsApp API, onde fica o QR Code' do
      create(:inbox_member, user: admin, inbox: inbox)

      ligar(admin)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'reconnect_via' => 'hibrido', 'ask_names' => [],
                                              'inbox_id' => inbox.id, 'hybrid' => true,
                                              'messages_still_go' => true)
      expect(Call.count).to eq(0)
    end

    it 'o atendente recebe a quem pedir, sem quebrar na caixa oficial (sem convite nem regra do membro)' do
      admin

      ligar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'reconnect_via' => nil, 'messages_still_go' => true)
      expect(response.parsed_body['ask_names']).to include('Rita Dona')
    end

    it 'janela de 24 horas fechada: o texto livre também espera o Híbrido, e o cartão não promete mensagem' do
      conversation.messages.incoming.update_all(created_at: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

      ligar

      expect(response.parsed_body).to include('error' => 'caixa_desconectada', 'hybrid' => true, 'messages_still_go' => false)
    end
  end

  describe 'telefone da ficha sem WhatsApp' do
    let(:outro) { '5511911112222' }

    before do
      contato.update!(phone_number: "+#{outro}")
      allow(motor).to receive(:endereco_do_numero).with(outro).and_return(nil)
    end

    it 'pergunta também pelo número da conversa (o da Meta) e liga por ele' do
      ligar

      expect(response).to have_http_status(:ok)
      expect(motor).to have_received(:endereco_do_numero).with(telefone)
      expect(motor).to have_received(:ligar).with(to: "#{telefone}@c.us", ref: 'r1')
    end

    it 'nenhum dos dois no WhatsApp: diz se a mensagem ainda chega pela conversa' do
      allow(motor).to receive(:endereco_do_numero).with(telefone).and_return(nil)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'oi')

      ligar

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'sem_whatsapp', 'hybrid' => true, 'messages_still_go' => true)
      expect(Call.count).to eq(0)
    end
  end

  it 'motor fora: tenta mais uma vez e não liga, sem registro' do
    allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 503))

    ligar

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'nao_ligou')
    expect(motor).to have_received(:ligar).twice
    expect(Call.count).to eq(0)
  end
end
