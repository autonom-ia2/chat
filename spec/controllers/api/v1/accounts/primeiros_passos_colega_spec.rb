require 'rails_helper'

# #4087 (5.10): o primeiro dia de quem não administra a conta.
RSpec.describe 'Primeiros passos: o primeiro dia do colega', type: :request do
  let(:account) { create(:account, name: 'Pneus Sul', locale: 'pt_BR') }
  let!(:admin) { create(:user, account: account, role: :administrator, name: 'Carla Souza', display_name: nil, email: 'carla@example.com') }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:vinculo) { account.account_users.find_by(user_id: ana.id) }
  let(:inbox) { create(:inbox, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/primeiros_passos/colega" }

  before { account.enable_features!('primeiros_passos_conversados') }

  def olhar(quem: ana)
    get url, headers: quem.create_new_auth_token, as: :json
    response.parsed_body if response.successful?
  end

  def chega(nome: 'Marcos', espera: 1.hour, escreveu: Time.current)
    contato = create(:contact, account: account, name: nome)
    conversa = create(:conversation, account: account, inbox: inbox, contact: contato)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: 'Tem pneu para Onix?',
                     sender: contato, created_at: escreveu)
    conversa.update_columns(waiting_since: espera.ago) # rubocop:disable Rails/SkipsModelValidations
    conversa
  end

  def responde(conversa, quem)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :outgoing, sender: quem)
  end

  it 'não existe sem a flag nem para quem administra a conta' do
    olhar(quem: admin)
    expect(response).to have_http_status(:not_found)

    account.disable_features!('primeiros_passos_conversados')
    olhar
    expect(response).to have_http_status(:not_found)
  end

  it 'só para gente nova que recebe conversas' do
    vinculo.update!(accepts_conversations: false)
    expect(olhar).to eq('situacao' => 'fora', 'de_vez' => false)

    vinculo.update!(accepts_conversations: true, created_at: 15.days.ago)
    expect(olhar).to eq('situacao' => 'fora', 'de_vez' => true)
  end

  describe 'ela atende em um canal' do
    before { create(:inbox_member, inbox: inbox, user: ana) }

    it 'mostra quem espera há mais tempo e diz se ela já respondeu alguém' do
      expect(olhar).to eq('situacao' => 'em_dia', 'respondeu' => false)

      chega(nome: 'Rita')
      marcos = chega(espera: 3.hours)
      expect(olhar).to include('situacao' => 'esperando', 'respondeu' => false)
      expect(response.parsed_body['conversa']).to include('id' => marcos.display_id, 'nome' => 'Marcos', 'texto' => 'Tem pneu para Onix?')

      # A resposta de outra pessoa não conta como dela.
      responde(marcos, admin)
      expect(olhar).to include('respondeu' => false)
      responde(marcos, ana)
      expect(olhar).to include('respondeu' => true)
      expect(response.parsed_body['conversa']['nome']).to eq('Rita')
    end

    it 'deixa de fora a antiga, a resolvida e a que está com outra pessoa' do
      chega(espera: 8.days)
      chega.resolved!
      chega.update!(assignee: admin)
      expect(olhar).to include('situacao' => 'em_dia')

      minha = chega
      minha.update!(assignee: ana)
      expect(olhar['conversa']).to include('id' => minha.display_id)
    end

    it 'quem escreveu no fim de semana ainda espera' do
      chega(espera: 50.hours)
      expect(olhar['conversa']).to include('nome' => 'Marcos')
    end

    describe 'num canal que só aceita resposta por 24 horas' do
      let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'agent_reply_time_window' => '24' }).inbox }

      it 'deixa de fora a que não aceita mais resposta' do
        chega(espera: 30.hours, escreveu: 30.hours.ago)
        expect(olhar).to include('situacao' => 'em_dia')
      end

      it 'muitas antigas que não aceitam mais resposta não escondem a recente' do
        stub_const('Onboarding::PrimeiroDia::OLHADAS', 2)
        4.times { |i| chega(nome: 'Rita', espera: (5.days - i.hours), escreveu: 4.days.ago) }
        chega
        expect(olhar['conversa']).to include('nome' => 'Marcos')
      end
    end

    it 'o agente não respondeu: o cliente é dela' do
      chega(espera: 10.minutes)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(instance_double(Autonomia::Agents::AgentInbox))
      expect(olhar['conversa']).to include('nome' => 'Marcos')
    end

    it 'a conversa que nasceu no nome do agente: dela só depois da vez dele, e nunca a de outra pessoa' do
      robo = create(:agent_bot, account: account)
      chega(espera: 1.minute).update!(ai_assignee: robo)
      chega(nome: 'Rita', espera: 2.hours).update!(assignee: admin)
      expect(olhar).to include('situacao' => 'em_dia')

      travel_to(10.minutes.from_now) { expect(olhar['conversa']).to include('nome' => 'Marcos') }
    end

    it 'deixa de fora a que o agente vai responder' do
      chega(espera: 1.minute)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(instance_double(Autonomia::Agents::AgentInbox))
      expect(olhar).to include('situacao' => 'em_dia')
    end

    it 'muitas com o agente na frente não escondem quem espera uma pessoa' do
      stub_const('Onboarding::PrimeiroDia::POR_VEZ', 2)
      com_o_agente = Array.new(3) { |i| chega(nome: 'Rita', espera: (240 - i).seconds) }
      chega(espera: 1.minute)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox) do |conversa|
        instance_double(Autonomia::Agents::AgentInbox) if com_o_agente.include?(conversa)
      end
      expect(olhar['conversa']).to include('nome' => 'Marcos')
    end

    it 'deixa de fora o grupo do WhatsApp' do
      canal = create(:channel_api, account: account)
      create(:inbox_member, inbox: canal.inbox, user: ana)
      grupo = create(:contact, account: account, name: 'Família', custom_attributes: { Waha::ContactChatId::CHAT_ID => '1203630@g.us' })
      conversa = create(:conversation, account: account, inbox: canal.inbox, contact: grupo)
      create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming, sender: grupo)
      conversa.update_columns(waiting_since: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
      expect(olhar).to include('situacao' => 'em_dia')
    end
  end

  describe 'ela ainda não atende em nenhum canal' do
    it 'a empresa não tem canal: aponta quem pode conectar' do
      expect(olhar).to eq('situacao' => 'sem_whatsapp', 'quem_ajuda' => 'Carla')
    end

    it 'com um canal, leva a ele; com vários, à lista' do
      inbox
      expect(olhar).to eq('situacao' => 'sem_canal', 'caixa_id' => inbox.id, 'quem_ajuda' => 'Carla')
      create(:inbox, account: account)
      expect(olhar).to eq('situacao' => 'sem_canal', 'quem_ajuda' => 'Carla')
    end

    it 'prefere quem a convidou, se ainda administra; e não mostra e-mail como nome' do
      bruno = create(:user, account: account, role: :administrator, name: 'Bruno Reis', display_name: nil, email: 'bruno@example.com')
      account.account_users.find_by(user_id: admin.id).update!(active_at: 1.minute.ago)
      vinculo.update!(inviter_id: bruno.id)
      expect(olhar['quem_ajuda']).to eq('Bruno')

      account.account_users.find_by(user_id: bruno.id).update!(role: :agent)
      expect(olhar['quem_ajuda']).to eq('Carla')

      admin.update!(name: 'carla@pneussul.com.br')
      expect(olhar).not_to have_key('quem_ajuda')
    end
  end
end
