require 'rails_helper'

# #3530 — as ferramentas da agente na ligação: as do dono e as três da voz.
RSpec.describe Autonomia::Agents::Voz::Ferramentas do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { criar_principal(account) }
  let(:ferramentas) { described_class.new(agent: agent, conversation: conversation) }

  it 'oferece as três ferramentas da voz' do
    expect(ferramentas.schemas.pluck(:name)).to include('consultar_base', 'chamar_alguem_da_equipe', 'encerrar_ligacao')
  end

  it 'encerrar_ligacao pede para desligar' do
    expect(ferramentas.executar('encerrar_ligacao', '{"combinado":"visita marcada"}', call_id: 'c1')).to eq(['{"ok":true}', :encerrar])
  end

  it 'chamar alguém avisa a equipe pela Atribuição' do
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!)

    saida, acao = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(acao).to be_nil
    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).to have_received(:fala_comecou!)
      .with(agent: agent, conversation: conversation, reason: 'human_requested', message: nil)
  end

  it 'sem a flag agente_so_informa, chamar alguém passa a conversa para a equipe, como no texto' do
    account.disable_features!('agente_so_informa')
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::Operate).to receive(:espelho_no_comando?).and_return(true)
    allow(conversation).to receive(:bot_handoff!)
    allow(Autonomia::Agents::NotaDoEncaminhamento).to receive(:postar)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).not_to have_received(:fala_comecou!)
    expect(conversation).to have_received(:bot_handoff!)
    expect(Autonomia::Agents::NotaDoEncaminhamento).to have_received(:postar).with(conversation)
  end

  it 'consultar a base sem pergunta não busca nada' do
    expect(ferramentas.executar('consultar_base', '{}', call_id: 'c1')).to eq(['{"trechos":[]}', nil])
  end

  it 'ferramenta que o agente não tem é recusada' do
    saida, acao = ferramentas.executar('apagar_tudo', '{}', call_id: 'c1')

    expect(acao).to be_nil
    expect(saida).to eq(Autonomia::Agents::Tools::Recusa.saida('unknown_tool'))
  end
end
