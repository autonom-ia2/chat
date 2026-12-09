require 'rails_helper'

# #3606 V8 — a ponte de voz morreu com uma ligação da agente em curso (processo morto, máquina caiu): o `ensure` da Ponte
# não roda, e o registro ficaria "em ligação com Bia" para sempre, com o cliente sem ninguém. A ponte renova um sinal
# de vida de cada ligação; a varredura (a cada minuto, no FimDoToqueJob) encerra a que ficou sem sinal e leva ao fim ruim.
describe Waha::Ligacoes::Ia::SemPonte do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:bia) { criar_principal(account, nome: 'Bia') }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, encerrar: nil) }
  let(:da_agente) { em_curso('C1', comecou_ha: 1.minute) }

  before do
    allow(ActionCable.server).to receive(:broadcast)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(Waha::Ligacoes::Ia::FimRuim).to receive(:avisar!)
  end

  def em_curso(provider_call_id, comecou_ha:, meta: { 'agente_ia' => bia.id }, **atributos)
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: provider_call_id, status: 'in_progress', started_at: comecou_ha.ago,
                  meta: meta, **atributos)
  end

  it 'a ligação da agente sem sinal de vida: encerra no motor, fecha como caiu e leva ao fim ruim' do
    described_class.varrer

    expect(motor).to have_received(:encerrar).with('C1')
    expect(da_agente.reload).to have_attributes(status: 'completed', end_reason: Waha::Ligacoes::Ia::Ponte::CAIU)
    expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).with(call: da_agente, agent: bia, motivo: :ponte_parou)
  end

  it 'a ponte está viva: não mexe' do
    Waha::Ligacoes::Ia::SinalDeVida.renovar(da_agente.id)

    described_class.varrer

    expect(da_agente.reload.status).to eq('in_progress')
    expect(Waha::Ligacoes::Ia::FimRuim).not_to have_received(:avisar!)
  ensure
    Waha::Ligacoes::Ia::SinalDeVida.apagar(da_agente.id)
  end

  it 'a que acabou de ser atendida ainda tem o prazo do primeiro sinal' do
    recente = em_curso('C2', comecou_ha: 5.seconds)

    described_class.varrer

    expect(recente.reload.status).to eq('in_progress')
  end

  it 'a ligação de uma pessoa da equipe, ou que uma pessoa assumiu, não é da ponte: não mexe' do
    pessoa = create(:user, account: account, role: :agent)
    da_pessoa = em_curso('C3', comecou_ha: 5.minutes, meta: {}, accepted_by_agent: pessoa)
    assumida = em_curso('C4', comecou_ha: 5.minutes, accepted_by_agent: pessoa)

    described_class.varrer

    expect(da_pessoa.reload.status).to eq('in_progress')
    expect(assumida.reload.status).to eq('in_progress')
  end

  it 'duas varreduras seguidas não repetem a mensagem nem o aviso' do
    da_agente

    2.times { described_class.varrer }

    expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).once
  end

  it 'o FimDoToqueJob roda a varredura a cada minuto' do
    allow(described_class).to receive(:varrer)

    Waha::Ligacoes::FimDoToqueJob.perform_now

    expect(described_class).to have_received(:varrer)
  end
end
