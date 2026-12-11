require 'rails_helper'

# #3540 — no máximo LeituraPesada::TOTAL leituras de arquivo ao mesmo tempo na instalação; o site e o arquivo pequeno não
# entram na conta. Os arquivos daqui são de poucos bytes: LEVE vai a zero, e todos contam, menos o do último exemplo.
RSpec.describe Autonomia::Agents::Knowledge::LeituraPesada do
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente Teste', agent_type: 'support') }

  def material(tipo = 'pdf')
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: tipo, reference: "m.#{tipo}", status: :pending).tap do |fonte|
      fonte.file.attach(io: StringIO.new('%PDF-1.4'), filename: "m.#{tipo}")
    end
  end

  def site
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: 'https://loja.com.br', status: :pending)
  end

  before do
    stub_const("#{described_class}::LEVE", 0)
    Redis::Alfred.delete(described_class::RODANDO)
  end

  after { Redis::Alfred.delete(described_class::RODANDO) }

  it 'runs the reading in a free slot and gives the slot back at the end' do
    expect(described_class.na_vaga(material) { 7 }).to eq(7)
    expect(Redis::Alfred.zcard(described_class::RODANDO)).to eq(0)
  end

  it 'does not run a reading above the limit' do
    lida = false
    described_class.na_vaga(material) do
      described_class.na_vaga(material) do
        expect(described_class.na_vaga(material) { lida = true }).to eq(described_class::SEM_VAGA)
      end
    end

    expect(lida).to be(false)
  end

  it 'gives the slot back when the reading fails' do
    expect { described_class.na_vaga(material) { raise ArgumentError } }.to raise_error(ArgumentError)
    expect(Redis::Alfred.zcard(described_class::RODANDO)).to eq(0)
  end

  it 'frees the slot of a process that died, after the validity' do
    described_class::TOTAL.times { |numero| Redis::Alfred.zadd(described_class::RODANDO, 1.minute.ago.to_f, "morta-#{numero}") }

    expect(described_class.na_vaga(material) { :lida }).to eq(:lida)
  end

  it 'leaves the site reading out of the count' do
    described_class::TOTAL.times { |numero| Redis::Alfred.zadd(described_class::RODANDO, 1.hour.from_now.to_f, "viva-#{numero}") }

    expect(described_class.na_vaga(site) { :lida }).to eq(:lida)
  end

  it 'leaves the small file out of the count' do
    stub_const("#{described_class}::LEVE", 1.kilobyte)
    described_class::TOTAL.times { |numero| Redis::Alfred.zadd(described_class::RODANDO, 1.hour.from_now.to_f, "viva-#{numero}") }

    expect(described_class.na_vaga(material) { :lida }).to eq(:lida)
  end
end
