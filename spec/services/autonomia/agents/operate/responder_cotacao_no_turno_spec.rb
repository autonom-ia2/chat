require 'rails_helper'

# #3281: o item `developer` do turno leva a cotação em andamento do contratado (`Contratados.contexto_da_cotacao`). Pega: a
# ligação sumir do Responder e o modelo voltar a esquecer a cotação no turno seguinte.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent_type) { 'custom' }
  let(:config) { {} }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: agent_type, status: :active,
                                     enabled: true, instruction: 'Atenda o cliente.', config: config)
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot)
  end

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
      example.run
    end
  end

  before do
    conversation.update!(ai_assignee: agent_bot)
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming, content: 'e a franquia?')
  end

  def contexto
    described_class.new(conversation: conversation.reload, agent_inbox: agent_inbox).send(:contexto_do_turno_com_passagem)
  end

  it 'com a cotação do contratado, o contexto do turno a leva' do
    allow(Autonomia::Agents::Contratados).to receive(:contexto_da_cotacao).and_return('Cotação de seguro auto em andamento')

    expect(contexto).to include('Cotação de seguro auto em andamento')
    expect(Autonomia::Agents::Contratados).to have_received(:contexto_da_cotacao).with(agent, conversation)
  end

  # De ponta a ponta, sem stub: agente Justos (o tipo do contratado é fixo depois de criado), cotação guardada e o Responder.
  describe 'com o agente Justos' do
    let(:agent_type) { 'sdr' }
    let(:config) { { 'contratado' => { 'modelo' => 'seguro_auto_justos' } } }

    it 'a cotação guardada entra no contexto do turno' do
      Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversation, agent: agent, quote_id: 'q-teste',
                                               chave_do_pedido: 'chave-teste', expira_em: 1.minute.ago)

      expect(contexto).to include(Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno::TEXTO_VENCIDA)
    end
  end

  # #3505: o agente com horário da equipe leva a situação da equipe agora no turno (não na instrução).
  it 'com horário da equipe, o contexto do turno diz a situação da equipe agora' do
    allow(Autonomia::Agents::HorarioDaEquipe).to receive(:contexto_do_turno).and_return('HORÁRIO DA EQUIPE NESTE TURNO: x')

    expect(contexto).to include('HORÁRIO DA EQUIPE NESTE TURNO: x')
    expect(Autonomia::Agents::HorarioDaEquipe).to have_received(:contexto_do_turno).with(agent)
  end

  it 'agente comum: o contexto do turno fica como antes' do
    expect(Autonomia::Agents::Contratados.contexto_da_cotacao(agent, conversation)).to be_nil
    expect(contexto.to_s).not_to include('Cotação de seguro auto')
  end
end
