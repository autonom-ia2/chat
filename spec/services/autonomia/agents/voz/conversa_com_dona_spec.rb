require 'rails_helper'

# #3606 C6 — a instrução da voz sabe de quem é o cliente, sem mudar o papel da agente.
describe Autonomia::Agents::Voz::ConversaComDona do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  it 'com dona, conta quem cuida do cliente e o que dizer se ele pedir por ela' do
    marina = create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina')
    conversation.update!(assignee: marina)

    bloco = described_class.bloco(conversation)

    expect(bloco).to include('Esta conversa já está com Marina, da equipe.', 'Se o cliente pedir por Marina')
    expect(bloco).not_to include('IA', 'recado')
  end

  it 'sem dona, não acrescenta nada' do
    expect(described_class.bloco(conversation)).to be_nil
  end
end
