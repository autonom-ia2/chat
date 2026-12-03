require 'rails_helper'

# #3363 — fixar e desafixar no topo da lista, e o que a pessoa tem fixado. Nada muda na conversa nem para os colegas.
RSpec.describe 'Conversas fixadas', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:pessoa) { create(:user, account: account, role: :agent) }
  let(:colega) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}" }

  before { [pessoa, colega].each { |membro| create(:inbox_member, user: membro, inbox: conversation.inbox) } }

  def fixar(user = pessoa, qual = conversation)
    post "#{base}/conversations/#{qual.display_id}/fixar", headers: user.create_new_auth_token, as: :json
  end

  def desafixar(user = pessoa)
    delete "#{base}/conversations/#{conversation.display_id}/fixar", headers: user.create_new_auth_token, as: :json
  end

  def fixadas(user = pessoa)
    get "#{base}/conversas_fixadas", headers: user.create_new_auth_token, as: :json
    response.parsed_body['payload']
  end

  it 'sem entrar, recusa' do
    post "#{base}/conversations/#{conversation.display_id}/fixar"
    expect(response).to have_http_status(:unauthorized)
    get "#{base}/conversas_fixadas"
    expect(response).to have_http_status(:unauthorized)
  end

  it 'fixa e desafixa só para quem pediu, e repetir dá no mesmo' do
    2.times { fixar }
    expect(response).to have_http_status(:ok)
    expect(ConversaFixada.pluck(:account_id, :user_id, :conversation_id)).to eq([[account.id, pessoa.id, conversation.id]])
    expect(fixadas).to eq([conversation.display_id])
    expect(fixadas(colega)).to eq([])

    2.times { desafixar }
    expect(response).to have_http_status(:ok)
    expect(fixadas).to eq([])
  end

  it 'desafixar não tira a fixação do colega' do
    fixar(colega)
    desafixar

    expect(fixadas(colega)).to eq([conversation.display_id])
  end

  it 'não muda a conversa nem avisa os colegas: só a própria pessoa ouve' do
    antes = conversation.reload.attributes
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    [-> { fixar }, -> { desafixar }].each do |acao|
      expect { acao.call }.to have_enqueued_job(ActionCableBroadcastJob)
        .exactly(:once).with([pessoa.pubsub_token], 'conversas_fixadas.mudaram', { account_id: account.id })
    end

    expect(conversation.reload.attributes).to eq(antes)
    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(a_string_starting_with('conversation'), any_args)
  end

  it 'quem não vê a conversa não fixa' do
    de_fora = create(:user, account: account, role: :agent)

    fixar(de_fora)

    expect(response).to have_http_status(:unauthorized)
    expect(ConversaFixada.count).to eq(0)
  end

  it 'robô não fixa nem lê fixadas, mesmo na caixa dele' do
    robo = create(:agent_bot, account: account)
    create(:agent_bot_inbox, inbox: conversation.inbox, agent_bot: robo)
    headers = { api_access_token: robo.access_token.token }

    post "#{base}/conversations/#{conversation.display_id}/fixar", headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    get "#{base}/conversas_fixadas", headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(ConversaFixada.count).to eq(0)
  end

  it 'conversa de outra conta não é achada' do
    outra = create(:conversation, account: create(:account))
    outra.update_columns(display_id: 987_654) # rubocop:disable Rails/SkipsModelValidations

    fixar(pessoa, outra)

    expect(response).to have_http_status(:not_found)
    expect(ConversaFixada.count).to eq(0)
  end

  it 'a fixada some quando a pessoa perde o acesso, e volta com ele' do
    fixar
    membro = InboxMember.find_by(user: pessoa, inbox: conversation.inbox)
    membro.destroy!
    expect(fixadas).to eq([])

    create(:inbox_member, user: pessoa, inbox: conversation.inbox)
    expect(fixadas).to eq([conversation.display_id])
  end

  it 'as listas pela API põem a fixada na frente só quando pedem' do
    nova = create(:conversation, account: account, inbox: conversation.inbox)
    conversation.update_columns(last_activity_at: 3.days.ago) # rubocop:disable Rails/SkipsModelValidations
    fixar
    em_ordem = lambda do |params|
      get "#{base}/conversations", params: { assignee_type: 'all' }.merge(params), headers: pessoa.create_new_auth_token
      response.parsed_body.dig('data', 'payload').pluck('id')
    end

    expect(em_ordem.call({})).to eq([nova.display_id, conversation.display_id])
    expect(em_ordem.call({ fixadas_primeiro: 1 })).to eq([conversation.display_id, nova.display_id])
  end

  it 'a fixação sai junto com a conversa e com a pessoa' do
    fixar
    fixar(colega)

    colega.destroy!
    expect(ConversaFixada.pluck(:user_id)).to eq([pessoa.id])
    conversation.destroy!
    expect(ConversaFixada.count).to eq(0)
  end

  it 'quem sai da conta perde o que fixou nela, e só nela; se voltar, começa sem nenhuma' do
    outra_conta = create(:account)
    create(:account_user, account: outra_conta, user: pessoa, role: :administrator)
    de_la = create(:conversation, account: outra_conta)
    ConversaFixada.fixar!(pessoa, de_la)
    fixar
    fixar(colega)

    # A saída também enfileira a limpeza da plataforma (caixas, times e preferências de aviso); sem ela, não há como voltar.
    perform_enqueued_jobs(only: Agents::DestroyJob) { pessoa.account_users.find_by(account: account).destroy! }

    expect(ConversaFixada.pluck(:user_id, :conversation_id))
      .to contain_exactly([pessoa.id, de_la.id], [colega.id, conversation.id])
    create(:account_user, account: account, user: pessoa, role: :administrator)
    expect(fixadas(pessoa.reload)).to eq([])
  end
end
