require 'rails_helper'

# #3530 — a agente atendeu no registro mas o áudio do motor não abriu: ninguém falou com o cliente. A ligação fecha como
# não atendida (não como "atendida e caiu") e a equipe é avisada.
describe Waha::Ligacoes::Ia::Ponte do
  let(:ponte) { described_class.new('call_id' => 1, 'agent_id' => 2) }
  let(:ligacao) { instance_double(Waha::Ligacoes::Ia::Ligacao, nao_falou: nil, desligar: nil, avisar_equipe: nil) }

  before { ponte.instance_variable_set(:@ligacao, ligacao) }

  it 'o áudio do motor não abriu: fecha como não atendida e avisa a equipe' do
    allow(ponte).to receive(:abrir_motor).and_raise(Waha::Ligacoes::Ia::Conexao::Fechada.new('o motor fechou'))

    expect { ponte.send(:abrir_motor_ou_marcar) }.to raise_error(Waha::Ligacoes::Ia::Conexao::Fechada)
    ponte.send(:desligar_conforme_o_fim)

    expect(ligacao).to have_received(:nao_falou).with(described_class::CAIU)
    expect(ligacao).not_to have_received(:desligar)
    expect(ligacao).to have_received(:avisar_equipe)
  end

  it 'a OpenAI caiu no meio da conversa: fecha como atendida que caiu e avisa a equipe' do
    ponte.send(:desligar_conforme_o_fim)

    expect(ligacao).to have_received(:desligar).with(described_class::CAIU)
    expect(ligacao).to have_received(:avisar_equipe)
  end
end
