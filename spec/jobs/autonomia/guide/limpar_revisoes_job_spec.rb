require 'rails_helper'

# A limpeza das revisões de conversas do Guia (#4085): 30 dias, de qualquer pessoa.
RSpec.describe Autonomia::Guide::LimparRevisoesJob do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def revisao(quando, quem: admin, status: 'concluida')
    Autonomia::Guide::Revisao.create!(account: account, user: quem, status: status, titulo: 'Revisão', pedido: 'Por quê',
                                      selecao: {}, ids: [1], limite: 300, created_at: quando)
  end

  it 'apaga a que passou de 30 dias e guarda a mais nova' do
    revisao(31.days.ago)
    nova = revisao(29.days.ago)

    described_class.perform_now
    expect(Autonomia::Guide::Revisao.pluck(:id)).to eq([nova.id])
  end

  it 'apaga também a de quem saiu da conta' do
    quem_saiu = create(:user, account: account, role: :agent)
    revisao(31.days.ago, quem: quem_saiu)
    AccountUser.find_by(account: account, user: quem_saiu).destroy!

    described_class.perform_now
    expect(Autonomia::Guide::Revisao.count).to eq(0)
  end

  it 'espera a que ainda está lendo' do
    lendo = revisao(31.days.ago, status: 'rodando')

    described_class.perform_now
    expect(Autonomia::Guide::Revisao.pluck(:id)).to eq([lendo.id])
  end
end
