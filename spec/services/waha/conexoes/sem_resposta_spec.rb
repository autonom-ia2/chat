require 'rails_helper'

# #3388 — o motor do WhatsApp sem resposta não prende uma linha do servidor web por pessoa.
describe Waha::Conexoes::SemResposta do
  let(:client) { instance_double(Waha::Client) }
  let(:boa) { { 'status' => 'WORKING' } }

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  def estado(sessao = 'vendas')
    described_class.estado(client, sessao)
  end

  def sem_resposta!
    allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
    expect { estado }.to raise_error(Waha::Client::Timeout)
  end

  it 'lê com o limite de tela, e com o motor normal pergunta a cada vez' do
    allow(client).to receive(:get_session).and_return(boa)

    expect([estado, estado]).to eq([boa, boa])
    expect(client).to have_received(:get_session).with('vendas', timeout: 5, max_retries: 0).twice
  end

  it 'sem resposta: por alguns segundos ninguém pergunta, nem por outra caixa; depois, a primeira resposta volta ao normal' do
    sem_resposta!
    travel(described_class::VEZ - 2.seconds) { expect { estado('suporte') }.to raise_error(Waha::Client::Timeout) }
    expect(client).to have_received(:get_session).once

    allow(client).to receive(:get_session).and_return(boa)
    travel(described_class::VEZ + 2.seconds) { expect([estado, estado('suporte'), estado]).to eq([boa] * 3) }
  end

  it 'enquanto uma tela pergunta de novo, as outras não perguntam junto' do
    sem_resposta!
    outra = nil
    allow(client).to receive(:get_session) do
      outra = begin
        estado('suporte')
      rescue Waha::Client::Timeout => e
        e.class
      end
      raise Waha::Client::Timeout, 'x'
    end

    travel(described_class::VEZ + 2.seconds) { expect { estado }.to raise_error(Waha::Client::Timeout) }
    expect(outra).to eq(Waha::Client::Timeout)
    expect(client).to have_received(:get_session).twice
  end

  it 'a conexão recusada também conta como falta de resposta' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::Error, 'recusada')
    2.times { expect { estado }.to raise_error(Waha::Client::Error) }

    expect(client).to have_received(:get_session).once
  end

  it 'o erro que o motor respondeu não é guardado, e mostra que ele voltou' do
    sem_resposta!
    allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('x', status: 404))

    travel(described_class::VEZ + 2.seconds) { 2.times { expect { estado }.to raise_error(Waha::Client::NotFound) } }
    expect(client).to have_received(:get_session).exactly(3).times
  end

  it 'resposta que não dá para ler é de uma caixa só, e não do motor' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::InvalidResponse, 'x')
    2.times { expect { estado }.to raise_error(Waha::Client::InvalidResponse) }

    expect(client).to have_received(:get_session).twice
  end

  it 'a caixa que não confere mostra que o motor voltou, e as outras perguntam' do
    recusa = Waha::Conexoes::SessaoDaCaixa::NaoConfere
    expect { described_class.consultar(:conectores) { raise Waha::Client::Timeout, 'x' } }.to raise_error(Waha::Client::Timeout)

    travel(described_class::VEZ + 2.seconds) do
      expect { described_class.consultar(:conectores) { raise recusa, 'x' } }.to raise_error(recusa)
      expect(described_class.consultar(:conectores) { boa }).to eq(boa)
    end
  end

  it 'cada pergunta tem a sua marca: os conectores sem resposta não escondem o estado' do
    allow(client).to receive(:get_session).and_return(boa)
    expect { described_class.consultar(:conectores) { raise Waha::Client::Timeout, 'x' } }.to raise_error(Waha::Client::Timeout)

    expect(estado).to eq(boa)
    expect { described_class.consultar(:conectores) { boa } }.to raise_error(Waha::Client::Timeout)
  end

  it 'esquecer faz a próxima consulta perguntar' do
    sem_resposta!
    described_class.esquecer
    allow(client).to receive(:get_session).and_return(boa)

    expect(estado).to eq(boa)
  end
end
