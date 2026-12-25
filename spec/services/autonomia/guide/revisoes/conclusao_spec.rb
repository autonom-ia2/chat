require 'rails_helper'

# #4082 — a leitura em lote termina e o Guia responde sozinho ao que a pessoa pediu, na mesma conversa.
RSpec.describe Autonomia::Guide::Revisoes::Conclusao do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: account, user: user, titulo: 'teste') }
  let(:turno) do
    Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'por que perco venda?', tela: 'home')
                           .tap { |um| um.update!(status: 'done', resposta: 'Comecei a ler.') }
  end
  let(:revisao) do
    Autonomia::Guide::Revisao.create!(account: account, user: user, turno: turno, status: 'rodando', titulo: 'Vendas perdidas',
                                      pedido: 'Por que perco venda', selecao: {}, ids: [1], posicao: 1, lidas: 1, limite: 300)
  end
  let(:resposta) { conversa.turnos.reload.last }

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    allow(Autonomia::Guide::Revisoes::Semaforo).to receive(:entrar).and_return(true)
    allow(Autonomia::Guide::Encaminhamento).to receive(:encaminhar)
  end

  def terminar = Autonomia::Guide::Revisoes::Lote.new(revisao).rodar

  it 'pede a resposta ao Guia, com o que a pessoa queria saber', :aggregate_failures do
    terminar

    expect(resposta).to have_attributes(pergunta: '', status: 'pending')
    expect(Autonomia::Guide::Encaminhamento).to have_received(:encaminhar) do |pedido, pergunta:, procurar:, **|
      expect([pedido, procurar]).to eq([resposta.pedido_id, true])
      expect(pergunta['mensagem']).to include('Por que perco venda', 'acao ler', "id #{revisao.id}")
      expect(pergunta['historico'].pluck(:content)).to eq(['por que perco venda?', 'Comecei a ler.'])
    end
  end

  it 'o cartão sabe qual resposta esperar, e deixa de esperar quando ela venceu', :aggregate_failures do
    expect(revisao.para_tela['conclusao']).to be_nil
    terminar
    expect(revisao.reload.para_tela['conclusao']).to eq(resposta.pedido_id)

    travel_to(1.hour.from_now) { expect(revisao.para_tela['conclusao']).to be_nil }
  end

  it 'quando o aviso entrou numa pergunta em curso, a resposta vem por ela' do
    terminar
    Autonomia::Guide::Turno.juntar(resposta.pedido_id, 'pedido-em-curso')

    expect(revisao.reload.para_tela['conclusao']).to eq('pedido-em-curso')
  end

  it 'a revisão que a pessoa parou não vira resposta', :aggregate_failures do
    revisao.update!(status: 'parada')
    terminar

    expect(conversa.turnos.count).to eq(1)
    expect(Autonomia::Guide::Encaminhamento).not_to have_received(:encaminhar)
  end

  it 'uma falha ao pedir a resposta não desfaz a leitura', :aggregate_failures do
    allow(Autonomia::Guide::Encaminhamento).to receive(:encaminhar).and_raise(Redis::CannotConnectError)
    terminar

    expect(revisao.reload.status).to eq('concluida')
    expect(resposta.status).to eq('failed')
    expect(revisao.para_tela['conclusao']).to be_nil
  end

  it 'na conversa fica só a fala do Guia, sem pergunta em branco', :aggregate_failures do
    terminar
    resposta.update!(status: 'done', resposta: 'Você perde por preço.')

    expect(conversa.historico.pluck(:role, :content)).to eq(
      [['user', 'por que perco venda?'], ['assistant', 'Comecei a ler.'], ['assistant', 'Você perde por preço.']]
    )
  end
end
