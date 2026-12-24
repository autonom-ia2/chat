require 'rails_helper'

# A sessão de voz do Guia (#4086): a chave fica no servidor, a conversa escrita continua, e a falha vira `Falhou`.
RSpec.describe Autonomia::Guide::Voz::SessaoLive do
  subject(:abrir) { described_class.new(account: account).abrir(sdp: 'oferta', historico: historico, locale: 'pt_BR') }

  let(:account) { create(:account) }
  let(:historico) { [{ role: 'user', content: 'Oi' }, { role: 'assistant', content: 'Olá!' }, { role: 'user', content: ' ' }] }
  let(:url) { 'https://api.openai.com/v1/live/sessions' }

  before do
    resolver = instance_double(Crm::Ai::CredentialResolver, resolve: credencial)
    allow(Crm::Ai::CredentialResolver).to receive(:new).with(account: account).and_return(resolver)
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!) { |base| base }
  end

  context 'with a credential' do
    let(:credencial) { { api_key: 'chave-de-teste', api_base: 'https://api.openai.com', source: :hook } }

    it 'devolve o id e a resposta do WebRTC, sem a chave', :aggregate_failures do
      stub_request(:post, url).to_return(status: 201, headers: { 'Content-Type' => 'application/json' },
                                         body: { session: { id: 'live_1' }, transport: { type: 'webrtc', sdp: 'volta' } }.to_json)

      expect(abrir.to_h).to eq(id: 'live_1', sdp: 'volta', origem_da_chave: :hook)
      expect(WebMock).to(have_requested(:post, url).with(headers: { 'Authorization' => 'Bearer chave-de-teste' }) do |pedido|
        corpo = JSON.parse(pedido.body)
        sessao = corpo['session']
        corpo['transport'] == { 'type' => 'webrtc', 'sdp' => 'oferta' } &&
          sessao['delegation'] == { 'type' => 'client' } &&
          sessao['input'].map { |m| [m['role'], m['content'].first['type']] } == [%w[user input_text], %w[assistant output_text]] &&
          sessao['instructions'].include?('português do Brasil')
      end)
    end

    it 'levanta Falhou quando a OpenAI recusa' do
      stub_request(:post, url).to_return(status: 429, body: '{}')

      expect { abrir }.to raise_error(described_class::Falhou, 'http_429')
    end

    it 'levanta Falhou quando a rede não responde' do
      stub_request(:post, url).to_timeout

      expect { abrir }.to raise_error(described_class::Falhou)
    end

    it 'levanta Falhou quando a resposta não é JSON' do
      stub_request(:post, url).to_return(status: 201, headers: { 'Content-Type' => 'application/json' }, body: '{cortado')

      expect { abrir }.to raise_error(described_class::Falhou)
    end

    it 'levanta Falhou quando a resposta vem sem o SDP' do
      stub_request(:post, url).to_return(status: 201, headers: { 'Content-Type' => 'application/json' }, body: { session: { id: 'live_1' } }.to_json)

      expect { abrir }.to raise_error(described_class::Falhou, 'resposta_incompleta')
    end
  end

  context 'without a credential' do
    let(:credencial) { nil }

    it 'levanta Falhou sem chamar a OpenAI' do
      expect { abrir }.to raise_error(described_class::Falhou, 'sem_chave')
    end
  end
end
