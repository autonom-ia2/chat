require 'rails_helper'

# #4087 (5.10): com função personalizada, a tela é só de quem opera conversas.
RSpec.describe Onboarding::PrimeiroDia do
  let(:account) { create(:account) }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:vinculo) { account.account_users.find_by(user_id: ana.id) }

  def situacao_com(*permissoes)
    vinculo.update!(custom_role: create(:custom_role, account: account, permissions: permissoes))
    described_class.new(account, vinculo.reload).to_h[:situacao]
  end

  it 'aparece para quem opera conversas, e não para quem só lê ou cuida de outra área' do
    expect(situacao_com('conversation_unassigned_manage')).to eq('sem_whatsapp')
    expect(situacao_com('conversation_view')).to eq('fora')
    expect(situacao_com('contact_manage')).to eq('fora')
  end

  it 'quem só cuida das não atribuídas não recebe a que está no nome do agente' do
    inbox = create(:inbox, account: account)
    create(:inbox_member, inbox: inbox, user: ana)
    conversa = create(:conversation, account: account, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :incoming)
    conversa.update_columns(waiting_since: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
    expect(situacao_com('conversation_unassigned_manage')).to eq('esperando')

    conversa.update!(ai_assignee: create(:agent_bot, account: account))
    expect(described_class.new(account, vinculo.reload).to_h[:situacao]).to eq('em_dia')
  end

  it 'quem a convidou com função de cuidar dos canais também pode liberá-la' do
    create(:user, account: account, role: :administrator, name: 'Carla Souza', display_name: nil, email: 'carla@example.com')
    rui = create(:user, account: account, role: :agent, name: 'Rui Melo', display_name: nil, email: 'rui@example.com')
    account.account_users.find_by(user_id: rui.id).update!(custom_role: create(:custom_role, account: account, permissions: ['inbox_manage']))
    vinculo.update!(inviter_id: rui.id)
    expect(described_class.new(account, vinculo).to_h[:quem_ajuda]).to eq('Rui')
  end
end
