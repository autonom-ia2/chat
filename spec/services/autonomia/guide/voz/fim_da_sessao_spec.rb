require 'rails_helper'
require 'async/http/endpoint'
require 'async/websocket/client'

# O servidor encerra a sessão que o navegador abriu e lê o uso final (#4086).
RSpec.describe Autonomia::Guide::Voz::FimDaSessao do
  subject(:segundos) { described_class.new(sessao).segundos }

  let(:account) { create(:account) }
  let(:sessao) do
    Autonomia::Guide::SessaoDeVoz.new(account: account, sessao_id: 'live_1', modelo: 'gpt-live-1.2', origem_da_chave: 'hook')
  end
  let(:credencial) { { api_key: 'chave-de-teste', api_base: 'https://api.openai.com', source: :hook } }
  let(:conexao) { instance_double(Async::WebSocket::Connection, write: nil, flush: nil) }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: credencial))
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!) { |base| base }
  end

  def chegam(*eventos)
    mensagens = eventos.map { |evento| Protocol::WebSocket::TextMessage.generate(evento) }
    allow(conexao).to receive(:read).and_return(*mensagens, nil)
    allow(Async::WebSocket::Client).to receive(:connect).and_yield(conexao)
  end

  it 'pede o fim na sessão certa e devolve os segundos do uso final', :aggregate_failures do
    chegam({ type: 'session.output_audio.delta' }, { type: 'session.closed', usage: { seconds: 41 } })

    expect(segundos).to eq(41)
    expect(Async::WebSocket::Client).to have_received(:connect) do |endereco, headers:|
      expect(endereco.url.to_s).to eq('wss://api.openai.com/v1/live/sessions/live_1/attach')
      expect(headers).to eq([['authorization', 'Bearer chave-de-teste']])
    end
    expect(conexao).to have_received(:write) { |mensagem| expect(JSON.parse(mensagem.buffer)).to eq('type' => 'session.close') }
  end

  it 'devolve nil quando a sessão já não existe na OpenAI' do
    resposta = instance_double(Protocol::HTTP::Response, status: 404)
    allow(Async::WebSocket::Client).to receive(:connect).and_raise(Async::WebSocket::ConnectionError.new('recusou', resposta))

    expect(segundos).to be_nil
  end

  it 'levanta Falhou, para tentar de novo, quando a OpenAI falha ou a conexão cai', :aggregate_failures do
    resposta = instance_double(Protocol::HTTP::Response, status: 503)
    allow(Async::WebSocket::Client).to receive(:connect).and_raise(Async::WebSocket::ConnectionError.new('fora', resposta))
    expect { described_class.new(sessao).segundos }.to raise_error(described_class::Falhou)

    allow(Async::WebSocket::Client).to receive(:connect).and_raise(Errno::ECONNREFUSED)
    expect { described_class.new(sessao).segundos }.to raise_error(described_class::Falhou)

    chegam({ type: 'session.output_audio.delta' })
    expect { described_class.new(sessao).segundos }.to raise_error(described_class::Falhou)
  end

  it 'levanta Falhou quando o endereço não resolve agora' do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).and_raise(Crm::Ai::ApiBaseGuard::BlockedError, 'invalid_api_base')

    expect { segundos }.to raise_error(described_class::Falhou)
  end

  it 'não usa uma chave de outra origem' do
    sessao.origem_da_chave = 'system'
    allow(Async::WebSocket::Client).to receive(:connect)

    expect(segundos).to be_nil
    expect(Async::WebSocket::Client).not_to have_received(:connect)
  end
end
