require 'rails_helper'

RSpec.describe Crm::Subjects::IdentifyJob do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:identifier) { instance_double(Crm::Subjects::Identifier, perform: nil) }

  def incoming(content)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: content)
  end

  before do
    allow(Crm::Config).to receive(:enabled?).and_return(true)
    allow(Crm::Subjects::Identifier).to receive(:new).and_return(identifier)
  end

  it 'pergunta pela última mensagem recebida' do
    message = incoming('Quero agentes de IA')

    described_class.perform_now(conversation.id, message.id)

    expect(Crm::Subjects::Identifier).to have_received(:new).with(conversation: conversation, message: message)
  end

  it 'deixa para o job da mensagem seguinte quando o cliente mandou outra na espera' do
    first = incoming('Oi')
    incoming('Quero agentes de IA')

    described_class.perform_now(conversation.id, first.id)

    expect(Crm::Subjects::Identifier).not_to have_received(:new)
  end

  # #4265: a propaganda não toma a vez da resposta do cliente, que é quem para a cadência e pode ser um "pare".
  it 'a mensagem de lista de transmissão que ficou com a equipe não toma a vez' do
    message = incoming('Não me mande mais mensagens')
    incoming('Promoção').update!(content_attributes: { Waha::ListaDeTransmissao::COM_A_EQUIPE => true })
    cancelador = instance_double(Crm::FollowUps::AutoFollowupCanceler, maybe_cancel: nil)
    allow(Crm::Assunto).to receive(:funil_atual).and_return(instance_double(Crm::Card))
    allow(Crm::FollowUps::AutoFollowupCanceler).to receive(:new).and_return(cancelador)

    described_class.perform_now(conversation.id, message.id)

    expect(identifier).to have_received(:perform)
    expect(Crm::FollowUps::AutoFollowupCanceler).to have_received(:new).with(card: anything, message: message)
  end

  it 'uma resposta da equipe na espera não impede a pergunta' do
    message = incoming('Quero agentes de IA')
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing, content: 'Claro!')

    described_class.perform_now(conversation.id, message.id)

    expect(identifier).to have_received(:perform)
  end

  it 'mensagem recuperada pelo Híbrido que não é mais a última do cliente não é perguntada de novo (#1638)' do
    recuperada = incoming('Texto real')
    recuperada.update!(content_attributes: { 'hybrid_recovered_at' => Time.current.utc.iso8601 })
    incoming('Mensagem seguinte, já decidida')

    described_class.perform_now(conversation.id, recuperada.id)

    expect(Crm::Subjects::Identifier).not_to have_received(:new)
  end
end
