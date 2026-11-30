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

  def texto(dono: agent)
    described_class.texto(conversation: conversa, agent: dono)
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

  it 'encerrar apaga a lista; sem conversa não levanta' do
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)

    described_class.encerrar(conversa: conversa, agent: agent)

    expect(texto).to be_nil
    expect { described_class.encerrar(conversa: nil, agent: agent) }.not_to raise_error
  end

  it 'o texto diz para não ler a lista e como cotar sem a seguradora na lista' do
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)

    expect(texto).to include('nunca leia a lista nem códigos ao cliente', '`ja_tem_seguro: true`, sem `classe_de_bonus`')
  end

  it 'vence em um dia' do
    described_class.guardar(conversa: conversa, agent: agent, seguradoras: seguradoras)

    travel(described_class::VALIDADE + 1.minute) { expect(texto).to be_nil }
  end
end
