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
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    ligar_a_chave(account, 60.days.ago)
  end

  def ligar_a_chave(conta, quando)
    create(:integrations_hook, account: conta, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-de-teste' },
                               created_at: quando)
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
    fato = 'Carla gastou R$ 7,50 com o Guia hoje (24/12). Nos outros dias, a média é de R$ 2,00.'
    expect(avisos.first.texto).to eq("#{fato}\n\nQuer ver quanto a conta está gastando com IA?")
  end

  it 'avisa uma vez por dia, mesmo rodando de hora em hora' do
    gastar(6.0)
    2.times { avisar }

    expect(avisos.count).to eq(1)
  end

  it 'a primeira passada fala só de hoje e de ontem, nunca de dias antigos, e de hora em hora não repete', :aggregate_failures do
    outra = create(:user, account: account, role: :agent, name: 'Bruno')
    (2..6).each { |dias| gastar(50, quando: dias.days.ago) }
    gastar(6.0, quando: 1.day.ago)
    gastar(6.0)
    gastar(7.0, quem: outra)
    Autonomia::Guide::GastoForaDoNormalJob.perform_now

    esperados = [[pessoa.id, '2026-12-23'], [pessoa.id, '2026-12-24'], [outra.id, '2026-12-24']]
    de_quem_e_de_quando = -> { avisos.reload.map { |aviso| [aviso.sinal['user_id'], aviso.chave.split(':').last] } }
    expect(de_quem_e_de_quando.call).to match_array(esperados)

    # Vira o dia no meio: 24 passadas depois, os mesmos três.
    24.times do
      travel 1.hour
      Autonomia::Guide::GastoForaDoNormalJob.perform_now
    end
    expect(de_quem_e_de_quando.call).to match_array(esperados)
  end

  it 'o aviso que passou do limite do dia sai no resumo do dia seguinte, sem vigia ligada, com a data e não "hoje"', :aggregate_failures do
    ('A'..'D').each { |nome| gastar(6.0, quem: create(:user, account: account, role: :agent, name: nome)) }
    avisar
    expect(avisos.where(estado: 'adiado').count).to eq(1)

    travel 12.hours
    2.times { Autonomia::Guide::GastoForaDoNormalJob.perform_now }

    expect(avisos.where('chave LIKE ?', 'resumo:%').count).to eq(1)
    resumo = avisos.find_by!('chave LIKE ?', 'resumo:%').texto
    expect(resumo).to include('gastou R$ 30,00 com o Guia em 24/12. É um valor alto para um dia.')
    expect(resumo).not_to include('hoje')
  end

  it 'quem administra duas contas recebe o resumo de cada uma', :aggregate_failures do
    outra = create(:account, locale: 'pt_BR')
    create(:account_user, account: outra, user: admin, role: :administrator)
    [account, outra].each do |conta|
      Autonomia::Guide::Aviso.create!(account: conta, user: admin, chave: "gasto:#{conta.id}:1:1:2026-12-23", estado: 'adiado', gravidade: 'agir',
                                      texto: 'Olhe isto.', created_at: 1.day.ago)
      described_class.new(conta).avisar!
    end

    resumos = Autonomia::Guide::Aviso.where('chave LIKE ?', 'resumo:%')
    expect(resumos.pluck(:account_id)).to contain_exactly(account.id, outra.id)
    expect(Autonomia::Guide::Aviso.where(estado: 'adiado')).to be_empty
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
    expect(avisos.first.texto).to include('valor alto para um dia')
  end

  it 'o gasto de quem administra é dito como dele' do
    gastar(6.0, quem: admin)
    avisar

    expect(avisos.first.texto).to start_with('Você gastou R$ 30,00')
  end

  it 'o que foi gasto depois da última passada de ontem também avisa, uma vez', :aggregate_failures do
    gastar(6.0, quando: 19.hours.ago)
    2.times { avisar }

    expect(avisos.count).to eq(1)
    expect(avisos.first.texto).to start_with('Carla gastou R$ 30,00 com o Guia ontem (23/12).')
  end

  it 'o dia é o da conta: 1h em UTC ainda é ontem em São Paulo' do
    account.update!(custom_attributes: { 'timezone' => 'America/Sao_Paulo' })
    gastar(6.0, quando: Time.zone.parse('2026-12-24 01:00:00'))
    avisar

    expect(avisos.first.texto).to include('ontem (23/12)')
  end

  it 'o que rodou antes de a conta ligar a chave dela foi por nossa conta: não avisa' do
    Integrations::Hook.find_by!(account: account).update!(created_at: 1.hour.ago)
    gastar(6.0, quando: 2.hours.ago)

    expect { avisar }.not_to change(avisos, :count)
  end

  it 'com a chave guardada ainda à espera de servir, o gasto sai pela nossa: não avisa' do
    gastar(6.0, quando: 2.hours.ago)
    create(:crm_ai_usage_event, account: account, feature: 'guia', model: 'gpt-6.2-sol', chave: 'plataforma', created_at: 1.hour.ago)

    expect { avisar }.not_to change(avisos, :count)
  end

  it 'depois que a chave da conta assume, só o gasto dela conta', :aggregate_failures do
    gastar(6.0, quando: 3.hours.ago)
    create(:crm_ai_usage_event, account: account, feature: 'guia', model: 'gpt-6.2-sol', chave: 'plataforma', created_at: 2.hours.ago)
    gastar(5.5, quando: 1.hour.ago)
    avisar

    expect(avisos.count).to eq(1)
    expect(avisos.first.texto).to start_with('Carla gastou R$ 27,50')
  end

  it 'o Jev, sempre por nossa conta, não esconde o gasto da conta' do
    gastar(6.0, quando: 2.hours.ago)
    create(:crm_ai_usage_event, account: account, feature: 'jev_guia', model: 'jev-1.13.0', chave: 'plataforma', created_at: 1.hour.ago)

    expect { avisar }.to change(avisos, :count).by(1)
  end

  it 'sem a chave da conta não avisa' do
    Integrations::Hook.where(account: account).delete_all
    gastar(6.0)

    expect { avisar }.not_to change(avisos, :count)
  end

  it 'quem administra duas contas recebe o aviso das duas' do
    outra = create(:account)
    ligar_a_chave(outra, 60.days.ago)
    create(:account_user, account: outra, user: admin, role: :administrator)
    gastar(6.0, quem: admin)
    Autonomia::Guide::Revisao.create!(account: outra, user: admin, status: 'concluida', titulo: 'R', pedido: 'P', selecao: {}, ids: [1],
                                      limite: 300, custo: 9)
    [account, outra].each { |conta| described_class.new(conta).avisar! }

    expect(Autonomia::Guide::Aviso.where(user: admin).pluck(:account_id)).to contain_exactly(account.id, outra.id)
  end

  it 'o trabalho de hora em hora passa pelas contas com chave própria, e a falha de uma não para as outras' do
    outra = create(:account)
    ligar_a_chave(outra, 60.days.ago)
    gastar(6.0)
    allow(described_class).to receive(:new).and_call_original
    allow(described_class).to receive(:new).with(outra).and_raise('caiu')

    Autonomia::Guide::GastoForaDoNormalJob.perform_now

    expect(avisos.count).to eq(1)
  end
end
