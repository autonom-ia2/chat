require 'rails_helper'

# #4010: quem vai responder o Direct depois do "Começar a vender".
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::ComoEntra do
  include_context 'with a venda na conversa'

  let(:como) { described_class.new(inbox) }

  it 'ninguém na conta: nasce a Ana; com uma Ana que não serve, a Clara', :aggregate_failures do
    expect(como.entrada.na_tela).to eq(acao: 'cria', nome: 'Ana')

    agente('ana', status: :paused, enabled: false)
    expect(described_class.new(inbox).entrada.na_tela).to eq(acao: 'cria', nome: 'Clara')
  end

  it 'a que já responde o Direct é usada' do
    dela = na_porta(agente('Clara'))

    expect(como.entrada).to have_attributes(acao: 'usa', nome: 'Clara', agente: dela)
  end

  it 'a que alguém parou volta' do
    dela = na_porta(agente('Clara'))
    dela.update!(status: :paused, enabled: false)

    expect(como.entrada).to have_attributes(acao: 'poe', nome: 'Clara', agente: dela)
  end

  it 'o único que serve entra; com dois, nasce uma nova', :aggregate_failures do
    clara = agente('Clara')
    expect(como.entrada).to have_attributes(acao: 'poe', agente: clara)

    agente('Duda')
    expect(described_class.new(inbox).entrada.na_tela).to eq(acao: 'cria', nome: 'Ana')
  end

  it 'a Lia, a parada, a interna e a que está em piloto não servem' do
    agente('Lia', agent_type: 'insurance_quote')
    agente('Parada', status: :paused, enabled: false)
    agente('Interna', actuation: :internal)
    agente('Piloto', config: { 'test_allowlist_phones' => ['+5511987654321'] })
    clara = agente('Clara')

    expect(como.entrada).to have_attributes(acao: 'poe', agente: clara)
  end

  it 'agente de outra conta não entra' do
    Autonomia::Agents::Agent.create!(account: create(:account), name: 'De fora', agent_type: 'custom', status: :active, enabled: true)

    expect(como.entrada.acao).to eq('cria')
  end

  it 'a Lia no Direct, ou um robô de outro sistema: a venda não cabe, e diz por quê', :aggregate_failures do
    na_porta(agente('Lia', agent_type: 'insurance_quote'))
    expect(como).to have_attributes(entrada: nil, recusa: 'agent_cannot_sell')

    outra = create(:channel_instagram, account: account).inbox
    AgentBotInbox.create!(inbox: outra, account: account, agent_bot: create(:agent_bot, account: account, outgoing_url: 'https://robo.example'))
    expect(described_class.new(outra)).to have_attributes(entrada: nil, recusa: 'outside_bot')
  end
end
