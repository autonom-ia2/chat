require 'rails_helper'

# #4083 — o botão que leva a pessoa até onde ela vê se a ação foi feita.
RSpec.describe Autonomia::Guide::TelaDoCliente do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:rita) { create(:contact, account: conta, name: 'Rita Souza') }
  let(:conversa) { create(:conversation, account: conta, contact: rita) }
  let(:card) do
    funil, etapa = create_crm_pipeline(account: conta, user: admin)
    conta.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Seguro do carro', contact: rita)
  end

  def tela(acao, alvo, user: admin)
    I18n.with_locale(:pt_BR) { described_class.new(account: conta, user: user).todas(acao, alvo).sole }
  end

  it 'o retorno de um card abre o card; sem card, a Agenda', :aggregate_failures do
    expect(tela('POST crm/follow_ups', { 'card_id' => [card.id.to_s], 'conversation_id' => [conversa.display_id.to_s] }))
      .to include('route_name' => 'crm_kanban_index', 'query' => { 'card_id' => card.id.to_s }, 'botao' => 'Ver o card de Rita Souza')
    expect(tela('POST crm/follow_ups', { 'conversation_id' => [conversa.display_id.to_s] }))
      .to include('route_name' => 'crm_calendar_index', 'botao' => 'Ver na Agenda')
  end

  it 'o card que vem no caminho da ação também abre' do
    expect(tela('POST crm/cards/:id/move', { 'id' => [card.id.to_s] })).to include('query' => { 'card_id' => card.id.to_s })
  end

  it 'a conversa e o contato abrem pelo número da tela, com o nome', :aggregate_failures do
    expect(tela('POST conversations/:conversation_id/labels', { 'conversation_id' => [conversa.display_id.to_s] }))
      .to include('route_name' => 'inbox_conversation', 'params' => { 'conversation_id' => conversa.display_id.to_s },
                  'botao' => 'Ver a conversa com Rita Souza')
    expect(tela('POST contacts/:id/call', { 'id' => [rita.id.to_s] }))
      .to include('route_name' => 'contacts_edit', 'params' => { 'contactId' => rita.id.to_s }, 'botao' => 'Ver o contato Rita Souza')
  end

  it 'quem não vê a conversa recebe o botão sem o nome' do
    agente = create(:user, account: conta, role: :agent)

    expect(tela('POST conversations/:conversation_id/labels', { 'conversation_id' => [conversa.display_id.to_s] }, user: agente))
      .to include('botao' => 'Ver a conversa')
  end

  it 'a macro em várias conversas dá um botão para cada' do
    outra = create(:conversation, account: conta, contact: create(:contact, account: conta, name: 'Marcos Lima'))
    numeros = [conversa, outra].map { |aberta| aberta.display_id.to_s }
    telas = I18n.with_locale(:pt_BR) do
      described_class.new(account: conta, user: admin).todas('POST macros/:id/execute', { 'conversation_ids' => numeros })
    end

    expect(telas.pluck('botao')).to eq(['Ver a conversa com Rita Souza', 'Ver a conversa com Marcos Lima'])
  end

  it 'sem cliente, a tela do assunto' do
    expect(tela('POST macros/:id/execute', {})).to include('route_name' => 'macros_wrapper', 'botao' => 'Ver se foi feito')
  end
end
