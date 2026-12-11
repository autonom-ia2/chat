require 'rails_helper'

# #3530 / #3606 — como a ligação da agente termina. A despedida com conversa e o cliente que desliga são o caminho feliz:
# nada muda. Todo outro fim passa por um ponto só (Ligacao#fim_ruim): a equipe fica sabendo o motivo e chama o cliente
# por escrito.
describe Waha::Ligacoes::Ia::Ponte do
  let(:ponte) { described_class.new('call_id' => 1, 'agent_id' => 2) }
  let(:ligacao) { instance_double(Waha::Ligacoes::Ia::Ligacao, nao_falou: true, desligar: true, fim_ruim: nil, depois: nil) }

  before { ponte.instance_variable_set(:@ligacao, ligacao) }

  def terminou(fim, cliente_falou: true)
    ponte.instance_variable_set(:@fim, fim)
    ponte.instance_variable_set(:@cliente_falou, cliente_falou)
    ponte.send(:desligar_conforme_o_fim).call
  end

  it 'o áudio do motor não abriu: fecha como não atendida e leva o cliente e a equipe ao fim ruim' do
    allow(ponte).to receive(:abrir_motor).and_raise(Waha::Ligacoes::Ia::Conexao::Fechada.new('o motor fechou'))

    expect { ponte.send(:abrir_motor_ou_marcar) }.to raise_error(Waha::Ligacoes::Ia::Conexao::Fechada)
    ponte.send(:desligar_conforme_o_fim).call

    expect(ligacao).to have_received(:nao_falou).with(described_class::CAIU)
    expect(ligacao).not_to have_received(:desligar)
    expect(ligacao).to have_received(:fim_ruim).with(:sem_audio)
  end

  %i[ia_caiu motor_sumiu sem_credito].each do |fim|
    it "#{fim}: fecha como atendida que caiu e leva ao fim ruim com o motivo" do
      terminou(fim)

      expect(ligacao).to have_received(:desligar).with(described_class::CAIU)
      expect(ligacao).to have_received(:fim_ruim).with(fim)
    end
  end

  it 'a ponte parou sem um fim marcado (deploy, erro inesperado): fecha como caiu e avisa que o serviço parou' do
    terminou(nil)

    expect(ligacao).to have_received(:desligar).with(described_class::CAIU)
    expect(ligacao).to have_received(:fim_ruim).with(:ponte_parou)
  end

  it 'despedida depois de o cliente falar (caminho feliz): desliga normal, sem mensagem nem aviso' do
    terminou(:despedida)

    expect(ligacao).to have_received(:desligar).with(described_class::DESLIGOU)
    expect(ligacao).not_to have_received(:fim_ruim)
    expect(ligacao).to have_received(:depois) # #3606: o combinado e o que o cliente escreveu vão por escrito
  end

  it 'despedida sem o cliente ter dito nada desde a saudação: a voz dele não chegou (sem som)' do
    terminou(:despedida, cliente_falou: false)

    expect(ligacao).to have_received(:desligar).with(described_class::SEM_SOM)
    expect(ligacao).to have_received(:fim_ruim).with(:sem_som)
  end

  it 'o cliente desligou (caminho feliz): o StatusJob fecha o registro, a ponte não faz nada' do
    terminou(:cliente)

    expect(ligacao).not_to have_received(:desligar)
    expect(ligacao).not_to have_received(:fim_ruim)
    expect(ligacao).to have_received(:depois)
  end

  it 'o registro fechou por outro caminho no mesmo instante (o cliente desligou a agente muda): o fim ruim vale' do
    allow(ligacao).to receive(:desligar).and_return(false)

    terminou(:ia_caiu)

    expect(ligacao).to have_received(:fim_ruim).with(:ia_caiu)
  end

  # #3642 A1 — a ferramenta que ainda roda quando a ligação acaba: a ponte marca o fim no registro antes de esperá-la (a
  # varredura não toma a espera por queda) e só depois pede o turno de depois, já com o resultado guardado.
  it 'com uma ferramenta rodando no fim, marca o fim, guarda o que não chegou e só então pede o turno de depois' do
    allow(ligacao).to receive_messages(fechar_na_ponte: nil, guardar_tardios: nil, esperar_tardios: nil)
    allow(Waha::Ligacoes::Ia::SinalDeVida).to receive(:apagar)
    stub_const('Waha::Ligacoes::Ia::EsperaDaFerramenta::ESPERA_NO_FIM', 0.05)
    fila = Queue.new
    ponte.send(:pendentes)['c1'] = Waha::Ligacoes::Ia::EsperaDaFerramenta::Pendente.new(
      chamada: { nome: 'consultar_pedido', argumentos: '{}', id: 'c1' }, thread: Thread.new { fila.pop }, desde: 0, janela: 8,
      prazo: 50, escreve: false, lembretes: 0
    )
    ponte.instance_variable_set(:@atendida_em, 1)
    ponte.instance_variable_set(:@fim, :cliente)

    ponte.send(:encerrar)
    fila << ['{}', nil]

    expect(ligacao).to have_received(:fechar_na_ponte).ordered
    expect(ligacao).to have_received(:guardar_tardios).with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'sem_resposta' }]).ordered
    expect(ligacao).to have_received(:depois).ordered
  end
end
