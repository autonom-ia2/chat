require 'rails_helper'

# #4082 — a forma do pedido de leitura não custa uma ida a mais ao modelo.
RSpec.describe Autonomia::Guide::LeituraPedida do
  let(:conta_e_admin) { create_account_and_user }
  let(:catalogo) { Autonomia::Guide::Consulta.new(account: conta_e_admin.first, user: conta_e_admin.last).catalogo }

  def pedida(recurso, parametros = {})
    leitura = described_class.new(recurso, parametros, catalogo: catalogo)
    [leitura.recurso, leitura.parametros]
  end

  it 'deixa como está o que já veio na forma certa', :aggregate_failures do
    expect(pedida('inboxes')).to eq(['inboxes', {}])
    expect(pedida('contacts/:id', { id: 12 })).to eq(['contacts/:id', { 'id' => 12 }])
    expect(pedida('crm/kanban', { 'pipeline_id' => 3 })).to eq(['crm/kanban', { 'pipeline_id' => 3 }])
  end

  it 'entende o id escrito no endereço', :aggregate_failures do
    expect(pedida('contacts/12')).to eq(['contacts/:id', { 'id' => '12' }])
    expect(pedida('conversations/5/messages')).to eq(['conversations/:conversation_id/messages', { 'conversation_id' => '5' }])
  end

  it 'entende o filtro escrito no endereço, e o do campo próprio vale mais' do
    expect(pedida('conversations?status=open&team_id=2', { 'team_id' => 7 })).to eq(['conversations', { 'status' => 'open', 'team_id' => 7 }])
  end

  it 'entende o id com o outro nome', :aggregate_failures do
    expect(pedida('contacts/:contact_id', { 'contact_id' => 12 })).to eq(['contacts/:id', { 'id' => 12 }])
    expect(pedida('contacts/:id', { 'contact_id' => 12 })).to eq(['contacts/:id', { 'id' => 12 }])
    expect(pedida('conversations/:conversation_id/messages', { 'id' => 5 }))
      .to eq(['conversations/:conversation_id/messages', { 'conversation_id' => 5 }])
  end

  # O id de outra coisa nunca vira o id do registro: seria ler o contato errado sem avisar.
  it 'não usa o id de outro recurso', :aggregate_failures do
    expect(pedida('contacts/:id', { 'inbox_id' => 3 })).to eq(['contacts/:id', { 'inbox_id' => 3 }])
    expect(pedida('contacts/:inbox_id', { 'inbox_id' => 3 })).to eq(['contacts/:inbox_id', { 'inbox_id' => 3 }])
  end

  it 'leva as duas etiquetas do filtro, e não lê sem o filtro que não sabe levar', :aggregate_failures do
    expect(pedida('conversations?labels[]=vip&labels[]=cliente')).to eq(['conversations', { 'labels' => %w[vip cliente] }])
    ['conversations?filtro[cor]=azul', 'conversations?labels[][name]=vip'].each do |composto|
      expect(catalogo).not_to include(pedida(composto).first)
    end
  end

  it 'lê um só quando a lista veio com id' do
    expect(pedida('contacts', { 'id' => 12 })).to eq(['contacts/:id', { 'id' => 12 }])
  end

  it 'diz o que existe quando não entende, e se cala sobre o que só se faz na tela', :aggregate_failures do
    expect(described_class.new('pipelines', {}, catalogo: catalogo).parecidas).to include('crm/pipelines')
    expect(described_class.new('nada_disso', {}, catalogo: catalogo).parecidas).to eq([])
    expect(described_class.new('autonomia/ferramentas_prontas/experimentar/:pedido', {}, catalogo: catalogo).parecidas).to eq([])
  end

  it 'não abre caminho para fora da conta', :aggregate_failures do
    ['../../../admin/users', '/api/v1/accounts/999/inboxes', 'contacts/../../999', 'contacts/12abc'].each do |recurso|
      expect(catalogo).not_to include(pedida(recurso).first)
    end
  end

  # A lista de valores era descartada sem aviso, e o total saía o da conta inteira.
  it 'o filtro com lista de valores chega à plataforma' do
    interna = instance_double(Autonomia::Guide::ChamadaInterna)
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_return(interna)
    allow(interna).to receive(:chamar).and_return(Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: '200', corpo: '{"payload":[]}'))
    consulta = Autonomia::Guide::Consulta.new(account: conta_e_admin.first, user: conta_e_admin.last)
    consulta.ler('conversations', { 'labels' => %w[vip cliente], 'team_id' => [] })

    expect(interna).to have_received(:chamar).with(:get, anything, filtros: { 'labels' => %w[vip cliente] })
  end

  it 'chega à plataforma de verdade' do
    conta, admin = conta_e_admin
    contato = conta.contacts.create!(name: 'Fulano de Tal')

    expect(Autonomia::Guide::Consulta.new(account: conta, user: admin).ler("contacts/#{contato.id}")).to include('Fulano de Tal')
  end
end
