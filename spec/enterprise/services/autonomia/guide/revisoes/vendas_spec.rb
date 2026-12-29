require 'rails_helper'

# #4082 — a revisão por vendas mostra o que a pessoa vê no CRM: sem a chave do CRM na função, nenhuma venda.
RSpec.describe Autonomia::Guide::Revisoes::Vendas do
  let(:conta_e_admin) { create_account_and_user }
  let(:account) { conta_e_admin.first }
  let(:caixa) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa) }

  around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

  before do
    funil = create_crm_pipeline(account: account, user: conta_e_admin.last).first
    account.crm_cards.create!(title: 'Venda', pipeline: funil, stage: funil.stages.first, contact: conversa.contact,
                              primary_conversation: conversa, inbox: caixa).update!(status: 'lost')
  end

  def total_para(chaves)
    pessoa = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: caixa, user: pessoa)
    funcao = create(:custom_role, account: account, permissions: chaves)
    account.account_users.find_by!(user: pessoa).update!(custom_role: funcao)
    described_class.new(account: account, user: pessoa, desfecho: 'perdida', periodo: 1.day.ago..1.day.from_now).total
  end

  it 'conta para quem tem crm_view, e não para quem só atende', :aggregate_failures do
    expect(total_para(%w[conversation_manage crm_view])).to eq(1)
    expect(total_para(%w[conversation_manage])).to eq(0)
  end
end
