require 'rails_helper'

# #4085 — o gasto de uma pessoa com o Guia que foge do normal dela vira um aviso para quem administra a conta.
RSpec.describe Autonomia::Guide::GastoForaDoNormal do
  let(:account) { create(:account, locale: 'pt_BR') }
  let!(:admin) { create(:user, account: account, role: :administrator, name: 'Rita') }
  let(:pessoa) { create(:user, account: account, role: :agent, name: 'Carla') }
  let(:avisos) { Autonomia::Guide::Aviso.where(account: account) }

  before do
    travel_to Time.zone.parse('2026-12-24 18:00:00')
    allow(Crm::Ai::ExchangeRate).to receive(:current).and_return({ rate: 5.0 })
    resolver = instance_double(Crm::Ai::CredentialResolver, resolve: { source: :hook })
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolver)
  end

  def gastar(usd, quando: Time.current, quem: pessoa)
    conversa = Autonomia::Guide::Conversa.create!(account: account, user: quem, titulo: 'Pedido')
    conversa.turnos.create!(account_id: account.id, user_id: quem.id, pedido_id: SecureRandom.uuid, pergunta: 'Pedido', status: 'done',
                            diagnostico: { 'custo_usd' => usd }, created_at: quando)
  end

  def revisar(usd)
    Autonomia::Guide::Revisao.create!(account: account, user: pessoa, status: 'concluida', titulo: 'Revisão', pedido: 'Por quê',
                                      selecao: {}, ids: [1], limite: 300, custo: usd)
  end

  def avisar = described_class.new(account).avisar!

  it 'avisa quem administra, com o gasto de hoje e o normal da pessoa', :aggregate_failures do
    (1..7).each { |dias| gastar(0.4, quando: dias.days.ago) }
    gastar(1.0)
    revisar(0.5)

    avisar

    expect(avisos.pluck(:user_id)).to eq([admin.id])
    expect(avisos.first.texto).to start_with('Carla usou R$ 7,50 com o Guia hoje. O normal é perto de R$ 2,00 por dia.')
  end

  it 'avisa uma vez por dia, mesmo rodando de hora em hora' do
    gastar(6.0)
    2.times { avisar }

    expect(avisos.count).to eq(1)
  end

  it 'até 3 vezes o normal não avisa' do
    (1..7).each { |dias| gastar(1.0, quando: dias.days.ago) }
    gastar(2.9)

    expect { avisar }.not_to change(avisos, :count)
  end

  it 'com menos de 7 dias de uso, só um dia acima de US$ 5 avisa', :aggregate_failures do
    gastar(0.1, quando: 1.day.ago)
    gastar(4.9)
    expect { avisar }.not_to change(avisos, :count)

    gastar(0.2)
    expect { avisar }.to change(avisos, :count).by(1)
    expect(avisos.first.texto).not_to include('normal')
  end

  it 'o gasto de quem administra é dito como dele' do
    gastar(6.0, quem: admin)
    avisar

    expect(avisos.first.texto).to start_with('Você usou R$ 30,00')
  end

  it 'na nossa chave não avisa: o gasto não é da conta' do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { source: :system }))
    gastar(6.0)

    expect { avisar }.not_to change(avisos, :count)
  end

  it 'o trabalho de hora em hora passa pelas contas que usaram o Guia, e a falha de uma não para as outras' do
    outra = create(:account)
    outra_pessoa = create(:user, account: outra, role: :administrator)
    Autonomia::Guide::Revisao.create!(account: outra, user: outra_pessoa, status: 'concluida', titulo: 'R', pedido: 'P', selecao: {},
                                      ids: [1], limite: 300, custo: 9)
    gastar(6.0)
    allow(described_class).to receive(:new).and_call_original
    allow(described_class).to receive(:new).with(outra).and_raise('caiu')

    Autonomia::Guide::GastoForaDoNormalJob.perform_now

    expect(avisos.count).to eq(1)
  end
end
