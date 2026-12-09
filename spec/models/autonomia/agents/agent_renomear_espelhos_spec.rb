require 'rails_helper'

# #3534 — renomear o agente leva o nome novo ao espelho (AgentBot) de cada vínculo: a bolha, a lista e o rodapé da
# conversa leem dele. Antes, só o cabeçalho (que lê o agente) mudava.
RSpec.describe Autonomia::Agents::Agent do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:outra_caixa) { create(:inbox, account: account) }
  let(:agent) do
    described_class.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                            actuation: :external, instruction: 'Atenda.')
  end

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  def conectar!(caixa)
    result = Autonomia::Agents::Operate::InboxConnector.new(agent: agent, inbox: caixa).perform(connect: true)
    raise 'connect failed' unless result.success?

    Autonomia::Agents::AgentInbox.kept.find_by!(inbox_id: caixa.id, autonomia_agent_id: agent.id)
  end

  it 'renames the mirror, so the message bubble shows the new name' do
    espelho = conectar!(inbox).agent_bot
    conversation = create(:conversation, account: account, inbox: inbox)
    mensagem = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                                sender: espelho)

    agent.update!(name: 'Victor')

    expect(espelho.reload.name).to eq('Victor')
    expect(mensagem.reload.push_event_data[:sender][:name]).to eq('Victor')
  end

  it 'renames the mirror of an archived link too, which may be reactivated later' do
    conectar!(inbox)
    arquivado = conectar!(outra_caixa)
    arquivado.update!(deleted_at: Time.current)

    agent.update!(name: 'Victor')

    expect(arquivado.agent_bot.reload.name).to eq('Victor')
  end

  it 'never renames a bot that is not a mirror (webhook bot)' do
    bot = conectar!(inbox).agent_bot
    bot.update!(outgoing_url: 'https://example.com/webhook')

    agent.update!(name: 'Victor')

    expect(bot.reload.name).to eq('Clara')
  end

  it 'leaves the mirror alone when the name does not change' do
    espelho = conectar!(inbox).agent_bot
    antes = espelho.updated_at

    agent.update!(instruction: 'Atenda com calma.')

    expect(espelho.reload.updated_at).to eq(antes)
  end
end
