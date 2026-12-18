require 'rails_helper'

# #3991 — a varredura diária dos vencimentos: enfileira as garantias que vencem nos próximos 30 dias sem o lembrete daquela data, e as
# que mandaram e esperam a confirmação do canal. Quem decide o resto é o lembrete.
RSpec.describe Autonomia::Agents::Contratados::VarreduraDosVencimentosJob, type: :job do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account) }
  let(:hoje) { Date.new(2027, 5, 31) }

  before do
    enable_test_encryption!
    travel_to Time.utc(2027, 5, 31, 13, 0, 0)
  end

  def emissao(chave, vence_em:, estado: 'emitida', lembrete: {})
    Autonomia::Agents::EmissaoDeGarantia.create!(account: account, conversation: conversa, chave_da_garantia: chave, estado: estado,
                                                 tentativa: 't', tentada_em: 60.days.ago, parcelas: 1, vence_em: vence_em,
                                                 lembrete: lembrete)
  end

  def enfileiradas
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:job] == Autonomia::Agents::Contratados::LembrarVencimentoJob }
                   .map { |job| job[:args].first }
  end

  it 'enfileira só as devidas', :aggregate_failures do
    devida = emissao('a', vence_em: hoje + 30)
    amanha = emissao('b', vence_em: hoje + 1)
    de_outra_data = emissao('c', vence_em: hoje + 10, lembrete: { 'para' => (hoje + 40).iso8601, 'estado' => 'entregue' })
    esperando_o_modelo = emissao('d', vence_em: hoje + 10, lembrete: { 'para' => (hoje + 10).iso8601, 'tentativas' => 1 })
    esperando_o_canal = emissao('e', vence_em: hoje - 1, lembrete: { 'para' => (hoje - 1).iso8601, 'estado' => 'enviado' })
    no_meio = emissao('l', vence_em: hoje + 10, lembrete: { 'para' => (hoje + 10).iso8601, 'estado' => 'mandando' })
    emissao('f', vence_em: hoje + 31)
    emissao('g', vence_em: hoje)
    emissao('h', vence_em: hoje + 10, estado: 'incerta')
    emissao('i', vence_em: nil)
    emissao('j', vence_em: hoje + 10, lembrete: { 'para' => (hoje + 10).iso8601, 'estado' => 'entregue' })
    emissao('k', vence_em: hoje + 10, lembrete: { 'para' => (hoje + 10).iso8601, 'estado' => 'dispensado' })
    emissao('n', vence_em: hoje + 40, lembrete: { 'para' => (hoje + 20).iso8601, 'estado' => 'enviado' })

    described_class.perform_now

    expect(enfileiradas).to match_array([devida, amanha, de_outra_data, esperando_o_modelo, esperando_o_canal, no_meio].map(&:id))
  end

  it 'dá a data da cotação à emitida que ficou sem ela na subida, e ela entra na varredura', :aggregate_failures do
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom')
    cotacao = Autonomia::Agents::CotacaoDeGarantia.create!(account: account, conversation: conversa, agent: agente, chave_do_pedido: 'p-1',
                                                           chave_da_garantia: 'm', expira_em: 1.day.from_now, dados_pessoais: {},
                                                           cotacao: { 'garantia' => { 'fim' => (hoje + 15).iso8601 } })
    sem_data = emissao('m', vence_em: nil).tap { |registro| registro.update!(cotacao: cotacao) }

    described_class.perform_now

    expect(sem_data.reload.vence_em).to eq(hoje + 15)
    expect(enfileiradas).to include(sem_data.id)
  end
end
