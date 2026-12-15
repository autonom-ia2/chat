require 'rails_helper'

# "Quem espera" sem grupos (#3943): com `sem_grupos=1`, grupo, lista de transmissão e canal do WhatsApp saem da lista e
# das contagens das abas, e a resposta diz quantos saíram de cada aba.
RSpec.describe ConversationFinder do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:whatsapp) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }

  let!(:cliente) { conversa({ 'waha_whatsapp_chat_id' => '5511900000000@c.us' }) }
  let!(:sem_chat_id) { conversa({}) }
  let!(:grupo) { conversa({ 'waha_whatsapp_chat_id' => '120363000000000001@g.us' }, assignee: admin) }
  let!(:grupo_pelo_jid) { conversa({ 'waha_whatsapp_chat_id' => ' ', 'waha_whatsapp_jid' => '120363000000000002@G.US ' }) }
  let!(:transmissao) { conversa({ 'waha_whatsapp_chat_id' => '178800000000@broadcast' }) }
  let!(:canal) { conversa({ 'waha_whatsapp_chat_id' => '120363000000000003@newsletter' }) }

  before { Current.account = account }

  def conversa(atributos, assignee: nil, inbox: whatsapp, source_id: SecureRandom.uuid)
    contato = create(:contact, account: account, custom_attributes: atributos)
    vinculo = create(:contact_inbox, contact: contato, inbox: inbox, source_id: source_id)
    create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: vinculo, assignee: assignee)
  end

  def finder(**params)
    described_class.new(admin, ActionController::Parameters.new({ assignee_type: 'all' }.merge(params)))
  end

  it 'deixa só os clientes na lista e nas contagens, e diz quantos saíram de cada aba' do
    result = finder(sem_grupos: '1', sort_by: 'waiting_since_asc').perform

    expect(result[:conversations]).to contain_exactly(cliente, sem_chat_id)
    expect(result[:count]).to eq(mine_count: 0, assigned_count: 0, unassigned_count: 2, all_count: 2,
                                 grupos: { me: 1, unassigned: 3, all: 4 })
    expect(finder(sem_grupos: '1').perform_meta_only[:count]).to eq(result[:count])
  end

  it 'com os grupos à mostra (sem_grupos=0), eles ficam na lista e são contados' do
    result = finder(sem_grupos: '0').perform

    expect(result[:conversations]).to include(cliente, grupo, transmissao, canal)
    expect(result[:count]).to eq(mine_count: 1, assigned_count: 1, unassigned_count: 5, all_count: 6,
                                 grupos: { me: 1, unassigned: 3, all: 4 })
  end

  it 'com o período da última mensagem, só conta os grupos do período' do
    [cliente, grupo].each { |c| create(:message, account: account, inbox: whatsapp, conversation: c, message_type: :incoming) }
    hoje = Time.zone.today.iso8601

    result = finder(sem_grupos: '1', ultima_mensagem_de: hoje, ultima_mensagem_ate: hoje).perform

    expect(result[:conversations]).to contain_exactly(cliente)
    expect(result[:count][:grupos]).to eq(me: 1, unassigned: 0, all: 1)
  end

  it 'sem o parâmetro, a lista e a resposta são as de sempre' do
    result = finder.perform

    expect(result[:conversations]).to contain_exactly(cliente, sem_chat_id, grupo, grupo_pelo_jid, transmissao, canal)
    expect(result[:count]).to eq(mine_count: 1, assigned_count: 1, unassigned_count: 5, all_count: 6)
  end

  it 'segue o mesmo critério do Crm::WhatsappGroupDetector, conversa por conversa' do
    pelo_vinculo = conversa({}, source_id: '120363000000000004@g.us')
    no_site = conversa({ 'waha_whatsapp_chat_id' => '120363000000000005@g.us' }, inbox: create(:inbox, account: account))
    todas = [cliente, sem_chat_id, grupo, grupo_pelo_jid, transmissao, canal, pelo_vinculo, no_site]

    na_lista = finder(sem_grupos: '1').perform[:conversations]

    expect(na_lista).to match_array(todas.reject { |c| Crm::WhatsappGroupDetector.group_conversation?(c) })
    expect(na_lista).to include(no_site)
    expect(na_lista).not_to include(pelo_vinculo)
  end
end
