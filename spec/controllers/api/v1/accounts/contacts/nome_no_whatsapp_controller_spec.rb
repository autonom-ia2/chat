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

  before do
    create(:inbox_member, user: agent, inbox: channel.inbox)
    allow(ConversaCanal::ClienteDoMotor).to receive(:para).and_return(client)
    allow(client).to receive(:contact).and_return('name' => '', 'pushname' => 'Marina')
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    liberar_a_vez
  end

  after { liberar_a_vez }

  def liberar_a_vez
    Redis::Alfred.delete('waha:nome_do_contato:ritmo:s1')
  end

  def corpo
    response.parsed_body.slice('sugestao', 'anterior').merge('nome' => response.parsed_body['payload']['name'])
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

  it 'abrir de novo mostra a resposta guardada, sem outra consulta; o nome escrito no painel não consulta' do
    allow(client).to receive(:contact).and_return('name' => 'Marina 1042', 'pushname' => 'Marina')
    2.times do
      abrir
      liberar_a_vez
      expect(corpo['sugestao']).to eq('Marina 1042')
    end
    expect(client).to have_received(:contact).once

    Rails.cache.clear
    Whatsapp::NomeTrocado.usar(contact.reload, 'Tonho')
    abrir
    expect(corpo).to eq('sugestao' => nil, 'anterior' => nil, 'nome' => 'Tonho')
    expect(client).to have_received(:contact).once
  end

  it 'sem vaga no motor, ou com outro celular da conta ainda sem resposta, o nome fica e nada falha' do
    contact.update!(name: 'Mari')
    contact.update!(additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Mari Duarte' })
    Redis::Alfred.set('waha:nome_do_contato:ritmo:s1', 1)
    abrir
    expect(corpo).to eq('sugestao' => 'Mari Duarte', 'anterior' => nil, 'nome' => 'Mari')

    liberar_a_vez
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's2' })
    allow(client).to receive(:contact).and_return('name' => 'Ana Lima', 'pushname' => 'Mari Duarte')
    abrir
    expect(corpo).to eq('sugestao' => 'Ana Lima', 'anterior' => nil, 'nome' => 'Mari')
  end

  it 'conversa do site: a mesma regra, com o celular em que o contato conversa; agenda igual ao painel, nada muda' do
    contact.update!(name: 'Marina', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina Luz' })
    conversation
    site = create(:conversation, account: account, contact: contact)
    create(:inbox_member, user: agent, inbox: site.inbox)
    allow(client).to receive(:contact).and_return('name' => 'Marina', 'pushname' => 'Marina Luz')

    2.times do
      post url, params: { conversation_id: site.display_id }, headers: headers, as: :json
      expect(corpo).to eq('sugestao' => nil, 'anterior' => nil, 'nome' => 'Marina')
    end
  end

  it 'agenda vazia, já consultada: o nome de perfil que chegou depois completa o do painel, com "Desfazer" e sem outra consulta' do
    abrir
    contact.reload.update!(name: 'Marina', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina Luz' })
    liberar_a_vez
    abrir

    expect(corpo).to eq('sugestao' => nil, 'anterior' => 'Marina', 'nome' => 'Marina Luz')
    expect(client).to have_received(:contact).once
  end

  it 'o nome que veio da agenda de outro celular fica, e "Desfazer" continua devolvendo o de antes' do
    abrir
    trocado = Whatsapp::NomeTrocado.registro(contact.reload, 'Marina', :agenda)
    contact.update!(name: 'Marina', additional_attributes: trocado.merge(Whatsapp::PerfilDoContato::NOME => 'Marina Luz',
                                                                         Whatsapp::NomeTrocado::AGENDA_USADA => true))
    abrir

    expect(corpo.slice('nome', 'anterior')).to eq('nome' => 'Marina', 'anterior' => 'Loja do Tonho')
  end

  it 'conversa do site, sem nenhum WhatsApp do contato: o nome fica' do
    contact.update!(name: 'Marina', additional_attributes: { Whatsapp::PerfilDoContato::NOME => 'Marina Luz' })
    site = create(:conversation, account: account, contact: contact)
    create(:inbox_member, user: agent, inbox: site.inbox)
    post url, params: { conversation_id: site.display_id }, headers: headers, as: :json

    expect(corpo['nome']).to eq('Marina')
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

  it 'nome gravado com token (o conector do WhatsApp) ou por automação não conta como escrito por pessoa; pelo Guia, conta' do
    contatos = "/api/v1/accounts/#{account.id}/contacts"
    post contatos, params: { name: 'Mari', phone_number: '+5511900000002' }, headers: { api_access_token: agent.access_token.token }, as: :json
    expect(Whatsapp::NomeTrocado.escrito?(account.contacts.find_by!(phone_number: '+5511900000002'))).to be(false)

    escrever = ->(nome) { Autonomia::Guide::ChamadaInterna.new(user: agent).chamar(:patch, "#{contatos}/#{contact.id}", corpo: { name: nome }) }
    escrever.call('Da automação')
    expect([contact.reload.name, Whatsapp::NomeTrocado.escrito?(contact)]).to eq(['Da automação', false])

    Autonomia::Guide::PeloGuia.durante { escrever.call('Tonho') }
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
