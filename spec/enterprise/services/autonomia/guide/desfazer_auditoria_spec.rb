require 'rails_helper'

# #4085: a função que o desfazer do Guia devolve fica no histórico de auditoria, como toda concessão (#1782).
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Desfazer do Guia: acesso na auditoria' do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agente) { create(:user, account: account, role: :agent) }
  let(:vinculo) { account.account_users.find_by!(user: agente) }
  let(:funcao) { create(:custom_role, account: account, name: 'Gerente') }
  let(:execucao) { Autonomia::Guide::Execucao.abrir(account: account, user: admin) }

  before { vinculo.update!(custom_role: funcao) }

  it 'registra a função que voltou e quem voltou a tê-la', :aggregate_failures do
    Autonomia::Guide::Diario.gravando(execucao, 0) { CustomRole.find(funcao.id).destroy! }
    expect(vinculo.reload.custom_role_id).to be_nil

    antes = Enterprise::AuditLog.maximum(:id)
    Autonomia::Guide::Desfazer.new(execucao: execucao.reload, user: admin).perform
    linhas = Enterprise::AuditLog.where('id > ?', antes)

    expect(vinculo.reload.custom_role_id).to eq(funcao.id)
    expect(linhas.find_by!(auditable_type: 'CustomRole')).to have_attributes(action: 'create', user: admin, associated: account)
    expect(linhas.find_by!(auditable_type: 'AccountUser'))
      .to have_attributes(auditable_id: vinculo.id, user: admin, audited_changes: { 'custom_role_id' => [nil, funcao.id] })
  end
end
# rubocop:enable RSpec/DescribeClass
