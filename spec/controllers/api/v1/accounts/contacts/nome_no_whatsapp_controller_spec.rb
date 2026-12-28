require 'rails_helper'

# #4260 — o nome do contato no painel da conversa: acertar, "Usar este nome" e "Desfazer".
RSpec.describe 'Nome do contato no WhatsApp', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }) }
  let(:contact) do
    create(:contact, account: account, name: 'Loja do Tonho', phone_number: '+5511900000001',
                     additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina' })
  end
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, contact: contact) }
  let(:client) { instance_double(Waha::Client) }
  let(:url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/nome_no_whatsapp" }
  let(:headers) { agent.create_new_auth_token }
  let(:corpo) { response.parsed_body.slice('sugestao', 'anterior').merge('nome' => response.parsed_body['payload']['name']) }

  before do
    create(:inbox_member, user: agent, inbox: channel.inbox)
    allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(client)
    allow(client).to receive(:contact).and_return('name' => '', 'pushname' => 'Marina')
  end

  def abrir
    post url, params: { conversation_id: conversation.display_id }, headers: headers, as: :json
  end

  it 'abrir o painel sugere o nome do perfil, e "Usar este nome" troca e continua acompanhando o WhatsApp' do
    abrir
    expect(corpo).to eq('sugestao' => 'Marina', 'anterior' => nil, 'nome' => 'Loja do Tonho')

    patch url, params: { name: 'Marina' }, headers: headers, as: :json
    expect(contact.reload.name).to eq('Marina')
    expect(Whatsapp::NomeTrocado.escrito?(contact)).to be(false)
  end

  it 'abrir o painel acerta o nome pela agenda, sem contar como escrito por quem abriu, e "Desfazer" devolve de vez' do
    allow(client).to receive(:contact).and_return('name' => 'Marina Duarte', 'pushname' => 'Marina')
    abrir
    expect(corpo).to eq('sugestao' => nil, 'anterior' => 'Loja do Tonho', 'nome' => 'Marina Duarte')
    expect(Whatsapp::NomeTrocado.escrito?(contact.reload)).to be(false)

    delete url, headers: headers, as: :json
    expect(corpo).to eq('sugestao' => nil, 'anterior' => nil, 'nome' => 'Loja do Tonho')

    abrir
    expect(corpo).to eq('sugestao' => nil, 'anterior' => nil, 'nome' => 'Loja do Tonho')
  end

  it '"Usar este nome" com o da agenda conta como escolha da pessoa' do
    patch url, params: { name: 'Marina Duarte' }, headers: headers, as: :json

    expect(Whatsapp::NomeTrocado.escrito?(contact.reload)).to be(true)
  end

  it 'celular sem resposta: sugere o último perfil, sem erro' do
    allow(client).to receive(:contact).and_raise(Waha::Client::Error.new('x', status: 500))
    abrir

    expect(response).to have_http_status(:success)
    expect(corpo['sugestao']).to eq('Marina')
  end

  it 'o nome que a pessoa escreve pela edição do contato fica marcado; editar outro campo, não' do
    patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}", params: { email: 'a@example.com' }, headers: headers, as: :json
    expect(Whatsapp::NomeTrocado.escrito?(contact.reload)).to be(false)

    patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}", params: { name: 'Tonho' }, headers: headers, as: :json
    expect(contact.reload.additional_attributes[Whatsapp::NomeTrocado::ESCRITO]).to eq('perfil' => 'Marina')
  end

  it 'o nome do perfil que a pessoa escolheu não dá lugar ao da agenda de outro celular' do
    patch url, params: { name: 'Marina' }, headers: headers, as: :json
    allow(client).to receive(:contact).and_return('name' => 'Tonho da Loja', 'pushname' => 'Marina')
    abrir

    expect(corpo).to eq('sugestao' => 'Tonho da Loja', 'anterior' => nil, 'nome' => 'Marina')
  end

  it 'nome gravado com token (o conector do WhatsApp) não conta como escrito por pessoa; pelo Guia, conta' do
    contatos = "/api/v1/accounts/#{account.id}/contacts"
    post contatos, params: { name: 'Mari', phone_number: '+5511900000002' }, headers: { api_access_token: agent.access_token.token }, as: :json
    expect(Whatsapp::NomeTrocado.escrito?(account.contacts.find_by!(phone_number: '+5511900000002'))).to be(false)

    Autonomia::Guide::ChamadaInterna.new(user: agent).chamar(:patch, "#{contatos}/#{contact.id}", corpo: { name: 'Tonho' })
    expect([contact.reload.name, Whatsapp::NomeTrocado.escrito?(contact)]).to eq(['Tonho', true])
  end

  it 'conversa de outro contato ou de caixa que a pessoa não vê é recusada' do
    outra = create(:conversation, account: account, inbox: channel.inbox)
    post url, params: { conversation_id: outra.display_id }, headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    escondida = create(:conversation, account: account, contact: contact)
    post url, params: { conversation_id: escondida.display_id }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'sem login é recusado' do
    post url, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
