require 'rails_helper'

# #4147: a ficha passou para outro WhatsApp, e a conversa é a mesma: a partir da troca, a IA lê o que veio depois, no texto e na ligação. Sem
# consulta antes dela, lê a conversa inteira. A parte do texto espera uma linha no Responder. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Operate::Responder, :aggregate_failures do
  let(:consulta) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(consulta::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:contato) do
    create(:contact, account: account, phone_number: '+5511987654321', custom_attributes: { 'waha_whatsapp_chat_id' => '5511987654321@c.us' })
  end
  let(:conversa) do
    create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox),
                          assignee: nil)
  end
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:vinculo) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:do_seguro) { 'Seu seguro vale até 10 de março.' }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    create(:carteira_apolice, account: account, contact: contato, dono_documento: '10020030088', numero: 'EX-000111', numero_chave: 'EX000111',
                              placa: 'ABC1D23')
    vinculo
    conversa.update!(ai_assignee: agent_bot)
  end

  def disse(texto, tipo = :incoming)
    travel 1.minute
    autor = tipo == :outgoing ? { sender: agent_bot } : {}
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: tipo, content: texto, **autor)
  end

  def consultou!
    entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: vinculo, origin_message_id: 1)
    expect(JSON.parse(consulta.new(agent: agent, params: {}, delivery: entrega).call)['situacao']).to eq('seguros')
  end

  def outro_whatsapp!
    travel 1.minute
    contato.reload.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000099@c.us' })
  end

  # O que a IA recebe no turno do texto e na ligação.
  def lido_pela_ia(mensagem)
    historico = nil
    resultado = Autonomia::Agents::AnswerResult.new(reply: 'Certo!', confidence: 0.9, handoff: { should: false, reason: nil },
                                                    used_knowledge: [], answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |history:, **|
      historico = history
      instance_double(Autonomia::Agents::Answerer, answer: resultado)
    end
    described_class.new(conversation: conversa.reload, agent_inbox: vinculo, reply_to_message_id: mensagem.id).perform
    { texto: historico.to_json, ligacao: Autonomia::Agents::LinhaDoTempo::Escritas.linhas(conversa.reload, agent).join("\n") }
  end

  it 'com consulta antes da troca, a IA lê a partir dela' do
    disse('Até quando vale meu seguro?')
    consultou!
    disse(do_seguro, :outgoing)
    outro_whatsapp!
    disse('Bom dia')

    lido = lido_pela_ia(disse('E o meu seguro?'))
    expect(lido.values).to all(include('Bom dia'))
    lido.each_value { |texto| expect(texto).not_to include(do_seguro) }
  end

  it 'sem consulta antes da troca, a conversa inteira continua com ela' do
    disse('Quero falar da minha renovação')
    disse('Claro, já te ajudo.', :outgoing)
    outro_whatsapp!
    disse('Bom dia')

    expect(lido_pela_ia(disse('Conseguiu ver?')).values).to all(include('renovação').and(include('já te ajudo')))
  end
end
