require 'rails_helper'

# #3388 — o motor do WhatsApp sem resposta não prende uma linha do servidor web por pessoa que olha a mesma caixa.
describe Waha::Conexoes::SemResposta do
  let(:client) { instance_double(Waha::Client) }

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  def ler(sessao = 'vendas')
    described_class.ler(client, sessao)
  end

  def sem_resposta!
    allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
    expect { ler }.to raise_error(Waha::Client::Timeout)
  end

  it 'lê com o limite de tela, e com o motor normal pergunta a cada vez' do
    allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING' })

    expect([ler, ler]).to eq([{ 'status' => 'WORKING' }] * 2)
    expect(client).to have_received(:get_session).with('vendas', timeout: 5, max_retries: 0).twice
  end

  it 'sem resposta: por alguns segundos ninguém pergunta de novo, e quem chega no meio não aumenta a espera' do
    sem_resposta!
    travel(described_class::VALE_POR - 2.seconds) { expect { ler }.to raise_error(Waha::Client::Timeout) }
    expect(client).to have_received(:get_session).once

    allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING' })
    travel(described_class::VALE_POR + 2.seconds) { expect(ler).to eq('status' => 'WORKING') }
  end

  it 'a conexão recusada também conta como falta de resposta' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::Error, 'recusada')
    2.times { expect { ler }.to raise_error(Waha::Client::Error) }

    expect(client).to have_received(:get_session).once
  end

  it 'a sessão que trava não esconde as outras' do
    sem_resposta!
    allow(client).to receive(:get_session).with('suporte', any_args).and_return({ 'status' => 'WORKING' })

    expect(ler('suporte')).to eq('status' => 'WORKING')
  end

  it 'o erro que o motor respondeu não é guardado' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('x', status: 404))
    2.times { expect { ler }.to raise_error(Waha::Client::NotFound) }

    expect(client).to have_received(:get_session).twice
  end

  it 'esquecer faz a próxima consulta perguntar' do
    sem_resposta!
    described_class.esquecer('vendas')
    allow(client).to receive(:get_session).and_return({ 'status' => 'WORKING' })

    expect(ler).to eq('status' => 'WORKING')
  end
end
