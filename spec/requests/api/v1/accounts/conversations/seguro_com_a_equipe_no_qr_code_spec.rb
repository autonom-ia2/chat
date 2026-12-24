require 'rails_helper'

# #4147 — a equipe resolve o seguro na conversa de WhatsApp por QR Code. O que ela diz vale para o número que perguntou: a ficha que passa
# para outro WhatsApp não leva o seguro junto, e o agente não fala com quem não perguntou. Os dados são fictícios.
RSpec.describe 'O seguro com a equipe, por QR Code', :aggregate_failures, type: :request do
  include ActiveJob::TestHelper

  let(:equipe) { Carteira::ComAEquipe }
  let(:account) do
    com_a_carteira!(conta_da_fase2).tap do |conta|
      conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG)
      Carteira::Leitor::Liberado.ligar!(conta)
    end
  end
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Exemplo') }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:caixa) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: caixa, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:marcela) do
    create(:contact, account: account, name: 'Marcela Exemplo', custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000031@c.us' })
  end
  let(:conversa) do
    create(:conversation, account: account, inbox: caixa, contact: marcela, assignee: nil,
                          contact_inbox: create(:contact_inbox, contact: marcela, inbox: caixa))
  end
  let!(:pergunta) do
    create(:message, account: account, conversation: conversa, inbox: caixa, message_type: :incoming, content: 'Meu seguro vence quando?')
  end
  let(:cpf) { '10020030088' }
  let(:base) { "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/seguro_com_a_equipe" }
  let!(:do_marido) { criar_apolice(create(:contact, account: account, name: 'João Exemplo'), dono_documento: cpf) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    create(:inbox_member, inbox: caixa, user: ana)
    conversa.update!(ai_assignee: vinculo.agent_bot)
    resposta = Autonomia::Agents::AnswerResult.new(reply: 'Vale até março.', confidence: 0.9, handoff: { should: false, reason: nil },
                                                   used_knowledge: [], answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: resposta))
    o_agente_passou!
  end

  def consultar
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: vinculo, origin_message_id: pergunta.id)
    JSON.parse(Autonomia::Agents::Tools::Native::SegurosDoCliente.new(agent: agent, params: {}, delivery: delivery).call)['situacao']
  end

  def o_agente_passou!
    expect(consultar).to eq('precisa_confirmar')
    conversa.reload.update!(assignee: ana, ai_assignee: nil)
  end

  def faixa
    get base, headers: ana.create_new_auth_token
    response.parsed_body['seguroComAEquipe']
  end

  def escolher_o_cliente!
    post base, params: { acao: 'cliente', evento: faixa['evento'], cliente: "pessoa:#{do_marido.contact_id}" },
               headers: ana.create_new_auth_token, as: :json
  end

  def o_agente_volta! = Carteira::ComAEquipeJob.new.perform(equipe.ultimo(conversa).id)

  def falas = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).pluck(:content)

  def outro_whatsapp!
    travel 1.second
    Contact.find(marcela.id).update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000099@c.us' })
  end

  it 'escolhido o cliente, o agente responde, e o número fica reconhecido só enquanto for o mesmo' do
    escolher_o_cliente!
    o_agente_volta!

    expect(falas).to eq(['Vale até março.'])
    expect(Carteira::Confirmacao.sole).to have_attributes(documento: cpf, numero: '5511900000031')
    expect(equipe::Reconhecido.new(conversa.reload).seguros).to contain_exactly(do_marido)

    outro_whatsapp!
    expect(equipe::Reconhecido.new(conversa.reload).seguros).to be_empty
    expect(consultar).to eq('precisa_confirmar')
  end

  it 'a ficha passa para outro WhatsApp depois do toque: nada é gravado para ele, o agente não fala, e a conversa fica com a equipe' do
    escolher_o_cliente!
    outro_whatsapp!
    o_agente_volta!

    expect(Carteira::Confirmacao.where(documento: cpf)).to be_empty
    expect(falas).to be_empty
    expect(conversa.reload.assignee).to eq(ana)
    expect(faixa).to be_nil
  end

  it 'a ficha ganha outro número desta caixa depois do toque: também não' do
    escolher_o_cliente!
    create(:contact_inbox, contact: marcela, inbox: caixa)
    o_agente_volta!

    expect(Carteira::Confirmacao.where(documento: cpf)).to be_empty
    expect(falas).to be_empty
    expect(conversa.reload.assignee).to eq(ana)
  end

  it 'o CPF que o número de antes mandou não é oferecido para o de agora' do
    equipe::Documento.lembrar_o_do_cliente(conversa.reload, cpf)
    expect(equipe::Documento.do_cliente(conversa.reload)).to eq(cpf)

    outro_whatsapp!
    expect(equipe::Documento.do_cliente(conversa.reload)).to be_nil
  end

  it 'o mesmo WhatsApp que passa do número para o código dele continua sendo quem perguntou' do
    travel 1.second
    do_numero = '5511900000031@c.us'
    codigo = '700000000001@lid'
    marcela.update!(custom_attributes: { 'waha_whatsapp_chat_id' => do_numero, 'waha_whatsapp_lid' => codigo })
    marcela.update!(custom_attributes: { 'waha_whatsapp_chat_id' => codigo, 'waha_whatsapp_jid' => do_numero, 'waha_whatsapp_lid' => codigo })

    expect(equipe.outro_numero?(conversa.reload, equipe.ultimo(conversa))).to be(false)
  end

  it 'passado o prazo da caixa, a faixa não fala de modelo' do
    caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge('agent_reply_time_window' => '24'))
    travel 25.hours

    expect(faixa).to include('foraDoPrazo' => true, 'porModelo' => false)
  end
end
