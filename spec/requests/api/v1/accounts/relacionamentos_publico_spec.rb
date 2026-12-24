require 'rails_helper'

# #4144 — "Criar campanha" do grupo: POST relacionamentos/publico transforma as pessoas num Público de Campanhas. Fictício.
RSpec.describe 'Público de Campanhas a partir da Lista de Relacionamentos', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:caminho) { "/api/v1/accounts/#{account.id}/relacionamentos/publico" }
  let(:ana) { pessoa('Ana Exemplo', phone_number: '+5511987654321') }
  let(:bia) { pessoa('Bia Exemplo', email: 'bia@exemplo.com.br') }
  let(:ligado) { { CAMPAIGN_JOURNEY_ENABLED: 'true', CAMPAIGN_IMPORT_ENABLED: 'true' } }

  def pessoa(nome, conta: account, **dados)
    create(:contact, account: conta, name: nome, email: nil, phone_number: nil, **dados)
  end

  def pedir(quem: admin, env: ligado, **corpo)
    with_modified_env(env) { post caminho, params: corpo, headers: quem.create_new_auth_token, as: :json }
  end

  def criar(*pessoas, **opcoes)
    pedir(pessoa_ids: pessoas.map(&:id), nome: 'Tem auto, não tem residencial', **opcoes)
    response.parsed_body
  end

  it 'cria o Público com as pessoas que podem receber e diz quantas ficaram de fora' do
    sem_contato = pessoa('Sem contato')
    nao_quer = pessoa('Não quer', phone_number: '+5511987654322', opted_out_at: Time.current)
    bloqueada = pessoa('Bloqueada', phone_number: '+5511987654323', blocked: true)

    corpo = criar(ana, bia, sem_contato, nao_quer, bloqueada)

    expect(response).to have_http_status(:created)
    publico = account.campaign_imports.find(corpo['publico_id'])
    expect(corpo).to include('entraram' => 2, 'de_fora' => 3)
    expect(publico).to have_attributes(name: 'Tem auto, não tem residencial', status: 'completed', user_id: admin.id)
    expect(publico).to be_audience
    expect(publico.campaign_import_rows.pluck(:contact_id)).to contain_exactly(ana.id, bia.id)
  end

  it 'tocar de novo devolve o mesmo Público; com outras pessoas, cria outro' do
    primeiro = criar(ana, bia)['publico_id']

    expect(criar(bia, ana)['publico_id']).to eq(primeiro)
    expect(criar(ana)['publico_id']).not_to eq(primeiro)
    expect(account.campaign_imports.count).to eq(2)
  end

  it 'com o telefone ou o e-mail de alguém corrigido, cria outro: o envio confere o que está na linha' do
    primeiro = criar(ana, bia)['publico_id']
    ana.update!(phone_number: '+5511987654399')
    segundo = criar(ana, bia)['publico_id']
    bia.update!(email: 'bia.nova@exemplo.com.br')

    expect([segundo, criar(ana, bia)['publico_id']]).not_to include(primeiro)
    expect(account.campaign_imports.count).to eq(3)
  end

  it 'com ninguém que possa receber, recusa com o código que a tela lê e não cria nada' do
    corpo = criar(pessoa('Sem contato'))

    expect([response.status, corpo['error']]).to eq([422, 'ninguem_recebe'])
    expect(account.campaign_imports.count).to eq(0)
  end

  it 'a pessoa de outra conta nunca entra' do
    de_fora = pessoa('De outra conta', conta: create(:account), phone_number: '+5511987654329')

    expect(criar(ana, de_fora)).to include('entraram' => 1, 'de_fora' => 1)
    criar(de_fora)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'recusa o pedido torto, sem criar nada' do
    [{ nome: 'Sem pessoas' }, { pessoa_ids: [], nome: 'Vazio' }, { pessoa_ids: ['abc'], nome: 'Letra' }, { pessoa_ids: [ana.id] },
     { pessoa_ids: [ana.id], nome: ' ' }, { pessoa_ids: [ana.id], nome: 'Ok', flow: 'x' }].each do |corpo|
      pedir(**corpo)
      expect(response).to have_http_status(:unprocessable_entity), corpo.inspect
    end
    expect(account.campaign_imports.count).to eq(0)
  end

  it 'só para quem pode criar campanha' do
    criar(ana, quem: create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:unauthorized)

    criar(ana, quem: create(:user, account: create(:account), role: :administrator))
    expect(response).to have_http_status(:unauthorized)
    expect(account.campaign_imports.count).to eq(0)
  end

  it 'com os Públicos desligados na instalação, 404' do
    [{ CAMPAIGN_JOURNEY_ENABLED: 'false', CAMPAIGN_IMPORT_ENABLED: 'true' },
     { CAMPAIGN_JOURNEY_ENABLED: 'true', CAMPAIGN_IMPORT_ENABLED: 'false' }].each do |env|
      criar(ana, env: env)
      expect(response).to have_http_status(:not_found)
    end
  end
end
