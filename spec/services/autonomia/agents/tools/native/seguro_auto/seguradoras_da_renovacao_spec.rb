require 'rails_helper'

# #3289: a lista de seguradoras da recusa `seguradora_anterior` passa para os próximos turnos até sair uma cotação.
# Pega: no turno seguinte à recusa, sem a lista, o modelo errar o código da seguradora de novo (C10 do teste ao vivo).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::SeguradorasDaRenovacao do
  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agent) { novo_agente }
  let(:seguradoras) { [{ 'codigo' => 5312, 'nome' => 'Bradesco Seguros' }, { 'codigo' => 5495, 'nome' => 'Zurich Minas Brasil' }] }

  around do |exemplo|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    exemplo.run
  ensure
    Rails.cache = original
  end

  def novo_agente
    Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
  end

  def texto(cotacao: nil, dono: agent)
    described_class.texto(conversation: conversa, agent: dono, cotacao: cotacao)
  end

  it 'sem recusa guardada: nada' do
    expect(texto).to be_nil
  end

  it 'depois da recusa: o texto com nome e código de cada seguradora, só deste agente', :aggregate_failures do
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)

    expect(texto).to start_with('Renovação em andamento nesta conversa')
    expect(texto).to include('`seguradora_anterior_codigo`', JSON.generate(seguradoras))
    expect(texto(dono: novo_agente)).to be_nil
  end

  it 'sem conversa (Testar, playground): não guarda nem levanta' do
    expect { described_class.guardar(conversa: nil, agent: agent, seguradoras: seguradoras) }.not_to raise_error
    expect(texto).to be_nil
  end

  it 'cotação desde a recusa encerra a lista; cotação de antes não' do
    antiga = instance_double(Autonomia::Agents::CotacaoDeAuto, created_at: 1.hour.ago)
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)
    nova = instance_double(Autonomia::Agents::CotacaoDeAuto, created_at: 1.minute.from_now)

    expect(texto(cotacao: antiga)).to include('Zurich Minas Brasil')
    expect(texto(cotacao: nova)).to be_nil
  end

  it 'vence em um dia' do
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)

    travel(described_class::VALIDADE + 1.minute) { expect(texto).to be_nil }
  end
end
