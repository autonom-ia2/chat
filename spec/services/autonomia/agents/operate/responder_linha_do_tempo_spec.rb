require 'rails_helper'

# #3606 PR2 — o agente de texto recebe no contexto do turno a mesma linha do tempo da agente de voz: a pessoa combinou
# algo por ligação no painel, e depois o agente, por escrito, sabe o combinado sem o cliente repetir. A nota da equipe só
# vai com a opção do agente (desligada por padrão: regra do #1630) e a Fase 2, e só neutralizada; as notas do sistema
# nunca (decisões do Rodrigo em 10/12, #3606).
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:fase2) { true }
  let(:le_notas) { true }
  let(:account) { conta_da_fase2(ligada: fase2) }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active,
                                     enabled: true, instruction: 'Atenda o cliente.',
                                     config: { Autonomia::Agents::Agent::NOTAS_DA_EQUIPE => le_notas })
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot)
  end
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
      example.run
    end
  end

  before do
    conversation.update!(ai_assignee: agent_bot)
    create(:call, conversation: conversation, provider: :waha, status: 'completed', accepted_by_agent: marina, duration_seconds: 240,
                  started_at: Time.current,
                  meta: { 'resumo' => { 'estado' => 'pronto', 'quis' => 'Mudar o plano', 'combinado' => 'Plano ouro a partir de janeiro' } })
    nota = create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, private: true,
                            sender: marina, content: 'Ela tem pressa, que chatice.')
    nota_neutralizada!(nota, 'O cliente tem pressa.')
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, private: true,
                     sender: agent_bot, content: 'Na ligação, o cliente pediu para falar com uma pessoa: mudar o plano',
                     content_attributes: { Autonomia::Agents::Voz::AvisoAEquipe::MARCA_DA_NOTA => true })
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming, content: 'e aí, ficou certo?')
  end

  def contexto
    described_class.new(conversation: conversation.reload, agent_inbox: agent_inbox).send(:contexto_do_turno_com_passagem)
  end

  it 'com a opção do agente, leva a ligação da pessoa, com o combinado, e a nota da Marina neutralizada; a do sistema, não' do
    expect(contexto).to include('Ligação do cliente, atendida por Marina, da equipe (4 min).',
                                'Ficou combinado: "Plano ouro a partir de janeiro".',
                                'Nota interna da equipe, de Marina: "O cliente tem pressa."',
                                Autonomia::Agents::LinhaDoTempo::REGRA_DAS_NOTAS)
    expect(contexto).not_to include('chatice', 'pediu para falar com uma pessoa')
  end

  context 'with a opção do agente desligada (o padrão)' do
    let(:le_notas) { false }

    it 'leva a ligação, mas nenhuma nota' do
      expect(contexto).to include('Ficou combinado: "Plano ouro a partir de janeiro".')
      expect(contexto).not_to include('pressa', 'pediu para falar', Autonomia::Agents::LinhaDoTempo::REGRA_DAS_NOTAS)
    end
  end

  context 'without a Fase 2' do
    let(:fase2) { false }

    it 'leva a ligação, mas nenhuma nota' do
      expect(contexto).to include('Ficou combinado: "Plano ouro a partir de janeiro".')
      expect(contexto).not_to include('pressa', 'pediu para falar', Autonomia::Agents::LinhaDoTempo::REGRA_DAS_NOTAS)
    end
  end
end
