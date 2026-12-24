require 'rails_helper'

# #4010: a faixa no alto de Seus posts, "Já chamei" e "Colocar de volta".
RSpec.describe 'Vendas no Direct', type: :request do
  include_context 'with a venda na conversa'

  let(:url) { "/api/v1/accounts/#{account.id}/vendas_no_direct" }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.contact.update!(name: 'Mari') } }
  let!(:sale) do
    Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: Time.current, phone: '+5511988881234')
  end
  let(:membro) { create(:user, account: account, role: :agent) }

  def pedir(verbo, caminho = nil, quem: user, **corpo)
    public_send(verbo, [url, caminho].compact.join('/'), params: corpo, headers: quem.create_new_auth_token, as: :json)
  end

  it 'traz quem espera e a caixa parada, com quem volta', :aggregate_failures do
    pedir(:get)
    expect(response.parsed_body['waiting'].sole).to include('name' => 'Mari', 'kind' => 'wants', 'sale_id' => sale.id)
    expect(response.parsed_body['stopped']).to eq([{ 'inbox_id' => inbox.id, 'entry' => { 'action' => 'cria', 'name' => 'Ana' },
                                                     'can_bring_back' => true }])

    na_porta(agente('Ana'))
    pedir(:get)
    expect(response.parsed_body['stopped']).to eq([])
  end

  it '"Chamar no WhatsApp" tira a pessoa, e "Ainda não falei" a devolve', :aggregate_failures do
    pedir(:put, "#{sale.id}/chamada", called: true)
    expect(response.parsed_body['waiting']).to eq([])
    expect(sale.reload.contacted_at).to be_present

    pedir(:put, "#{sale.id}/chamada", called: false)
    expect(response.parsed_body['waiting'].sole).to include('name' => 'Mari')
    expect(sale.reload.contacted_at).to be_nil
  end

  it 'quem não vê a conversa não a lê nem marca, e a pessoa de outra conta não existe', :aggregate_failures do
    pedir(:get, quem: membro)
    expect(response.parsed_body).to eq('waiting' => [], 'stopped' => [], 'not_started' => [])

    pedir(:put, "#{sale.id}/chamada", quem: membro, called: true)
    expect(response).to have_http_status(:unauthorized)
    expect(sale.reload.contacted_at).to be_nil

    de_fora = create(:user, account: create(:account), role: :administrator)
    de_la = "/api/v1/accounts/#{de_fora.accounts.first.id}/vendas_no_direct/#{sale.id}/chamada"
    put de_la, params: { called: true }, headers: de_fora.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'coloca de volta quem a tela mostrou; quem não mexe em agentes não coloca ninguém', :aggregate_failures do
    create(:inbox_member, inbox: inbox, user: membro)
    pedir(:post, 'volta', quem: membro, inbox_id: inbox.id, entry: { action: 'cria', name: 'Ana' })
    expect(response).to have_http_status(:forbidden)
    expect(Autonomia::Agents::Agent.where(account: account)).to be_empty

    pedir(:post, 'volta', inbox_id: inbox.id, entry: { action: 'cria', name: 'Ana' })
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['attendant']).to include('name' => 'Ana')
    expect(Autonomia::Agents::QuemResponde.porta_da_caixa(inbox).agent.name).to eq('Ana')

    pedir(:post, 'volta', inbox_id: inbox.id, entry: { action: 'cria', name: 'Clara' })
    expect(response.parsed_body['attendant']).to include('name' => 'Ana')
  end

  it 'o que não começou a vender aparece para quem pode mudar aquele cuidado', :aggregate_failures do
    do_post = { 'kind' => 'post', 'perfil' => "instagram-#{inbox.channel_id}", 'post_id' => '99' }
    [[do_post, inbox.id], [{ 'kind' => 'ad', 'ad_id' => '6100' }, nil]].each do |alvo, inbox_id|
      pedido = Crm::MetaAds::ComentariosIa::Venda::Pedido.new(account, alvo)
      pedido.nao_deu!(pedido.abrir!(texto: "Curso #{'x' * 100}", inbox_id: inbox_id), 'outside_bot')
    end
    create(:inbox_member, inbox: inbox, user: membro)

    pedir(:get)
    expect(response.parsed_body['not_started']).to contain_exactly(
      { 'kind' => 'post', 'target_id' => '99', 'perfil' => do_post['perfil'], 'error' => 'outside_bot',
        'sells_text' => "Curso #{'x' * 71}...", 'selling' => false },
      { 'kind' => 'ad', 'target_id' => '6100', 'perfil' => nil, 'error' => 'outside_bot', 'sells_text' => nil,
        'selling' => false }
    )
    pedir(:get, quem: membro)
    expect(response.parsed_body['not_started']).to eq([])

    cuida = CustomRole.create!(account: account, name: 'Cuida dos posts', permissions: %w[posts_manage])
    AccountUser.find_by(account: account, user: membro).update!(custom_role: cuida)
    pedir(:get, quem: membro)
    expect(response.parsed_body['not_started'].pluck('kind')).to eq(['post'])

    # Gerenciar as caixas não abre a tela do post de uma caixa que ela não vê.
    InboxMember.find_by(inbox: inbox, user: membro).destroy!
    cuida.update!(permissions: %w[posts_manage inbox_manage])
    pedir(:get, quem: membro)
    expect(response.parsed_body['not_started']).to eq([])
  end

  it 'o que não deu sai da faixa quando quem o vê na faixa leu o motivo, e diz se já vendia', :aggregate_failures do
    care.update!(target_kind: 'post', target_id: '99')
    pedido = Crm::MetaAds::ComentariosIa::Venda::Pedido.new(account, { 'kind' => 'post', 'perfil' => 'instagram-1', 'post_id' => '99' })
    pedido.nao_deu!(pedido.abrir!(texto: 'Curso', inbox_id: inbox.id), 'try_again')

    pedir(:put, 'visto', quem: membro, kind: 'post', target_id: '99')
    pedir(:get)
    expect(response.parsed_body['not_started'].sole).to include('target_id' => '99', 'selling' => true)

    pedir(:put, 'visto', kind: 'post', target_id: '99')
    expect(response).to have_http_status(:no_content)
    pedir(:get)
    expect(response.parsed_body['not_started']).to eq([])
    expect(pedido.atual).to include('status' => 'failed', 'sells_text' => 'Curso')
  end

  it 'com a chave desligada, nada disso existe', :aggregate_failures do
    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    [-> { pedir(:get) }, -> { pedir(:put, "#{sale.id}/chamada", called: true) }, -> { pedir(:post, 'volta', inbox_id: inbox.id) },
     -> { pedir(:put, 'visto', kind: 'post', target_id: '99') }].each do |pedido|
      pedido.call
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'a caixa de entrada filtra quem quis comprar neste post, só da conta', :aggregate_failures do
    create(:conversation, account: account, inbox: inbox)
    lista = ->(id) { ConversationFinder.new(user, { status: 'all', quis_comprar: id }).perform[:conversations].map(&:id) }
    Current.account = account
    expect(lista.call(care.id.to_s)).to eq([conversation.id])
    expect(lista.call('0')).to eq([])
  ensure
    Current.reset
  end

  describe 'o que o agente vende' do
    let(:ana) { na_porta(agente('Ana')) }

    def vendas(quem: user)
      get "/api/v1/accounts/#{account.id}/autonomia/agents/#{ana.id}/vendas", headers: quem.create_new_auth_token, as: :json
      response.parsed_body['sales']
    end

    it 'lê dos posts que vendem nas caixas dele, do mais novo para o mais antigo', :aggregate_failures do
      novo = create(:crm_meta_ads_comment_care, account: account, inbox: inbox, target_id: '99', sells_text: 'Livro', selling_since: 1.hour.ago)
      create(:crm_meta_ads_comment_care, account: account, inbox: inbox, target_id: '98', sells_text: 'Parado', selling_since: nil)
      create(:crm_meta_ads_comment_care, account: account, inbox: create(:channel_instagram, account: account).inbox, target_id: '97',
                                         sells_text: 'De outra caixa', selling_since: 1.hour.ago)

      expect(vendas.pluck('text')).to eq(%w[Livro Curso])
      expect(vendas.first).to eq('care_id' => novo.id, 'kind' => 'post', 'target_id' => '99', 'perfil' => "instagram-#{inbox.channel_id}",
                                 'text' => 'Livro', 'can_change' => true)

      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
      expect(vendas).to eq([])
    end
  end
end
