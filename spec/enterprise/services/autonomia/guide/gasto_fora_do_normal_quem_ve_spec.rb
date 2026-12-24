require 'rails_helper'

# #4085 — o aviso de gasto vai a quem vê os custos da conta, e some para quem deixa de ver.
RSpec.describe Autonomia::Guide::GastoForaDoNormal do
  let(:account) { create(:account) }
  let(:financeiro) { create(:custom_role, account: account, permissions: ['financial_view']) }
  let(:integracoes) { create(:custom_role, account: account, permissions: ['integration_manage']) }

  def pessoa_com(funcao)
    create(:user, account: account, role: :agent).tap do |user|
      account.account_users.find_by!(user: user).update!(custom_role: funcao)
    end
  end

  it 'chega à função com financial_view, e não à de integrações nem ao agente comum', :aggregate_failures do
    allow(Crm::Ai::ExchangeRate).to receive(:current).and_return({ rate: 5.0 })
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' },
                               created_at: 60.days.ago)
    quem_ve = pessoa_com(financeiro)
    pessoa_com(integracoes)
    gastou = create(:user, account: account, role: :agent)
    Autonomia::Guide::Revisao.create!(account: account, user: gastou, status: 'concluida', titulo: 'R', pedido: 'P', selecao: {}, ids: [1],
                                      limite: 300, custo: 9)

    described_class.new(account).avisar!

    aviso = Autonomia::Guide::Aviso.where(account: account).sole
    expect(aviso.user_id).to eq(quem_ve.id)
    expect(Autonomia::Guide::AcessoDoTurno.de(account, quem_ve).recebe_aviso?(aviso.id)).to be(true)

    account.account_users.find_by!(user: quem_ve).update!(custom_role: integracoes)
    expect(Autonomia::Guide::AcessoDoTurno.de(account, quem_ve).recebe_aviso?(aviso.id)).to be(false)
  end
end
