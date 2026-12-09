require 'rails_helper'

# #3530 — a sessão da OpenAI Realtime: a chave é sempre a da conta, nunca a da plataforma.
RSpec.describe Autonomia::Agents::Voz::Sessao do
  let(:account) { create(:account) }

  it 'usa a chave de IA da própria conta' do
    stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, body: '{}')
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-da-conta' })

    expect(described_class.chave(account)).to include(api_key: 'chave-da-conta', source: :hook)
  end

  it 'sem chave própria não atende, nem com a chave da plataforma configurada' do
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'da-plataforma', source: :system }))

    expect(described_class.chave(account)).to be_nil
  end

  it 'monta o endereço WebSocket da Realtime com o modelo' do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).with('https://api.openai.com/').and_return('https://api.openai.com')
    with_modified_env(AGENTE_VOZ_MODELO: 'gpt-realtime-x') do
      expect(described_class.endereco(api_base: 'https://api.openai.com/')).to eq('wss://api.openai.com/v1/realtime?model=gpt-realtime-x')
    end
  end

  it 'o endereço da conta passa pela trava dos outros caminhos de IA: http e endereço interno são recusados' do
    expect { described_class.endereco(api_base: 'http://api.openai.com') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect { described_class.endereco(api_base: 'https://169.254.169.254') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
  end

  it 'configura a sessão de áudio a 24 kHz com as ferramentas' do
    mensagem = described_class.configurar(agent: nil, instrucoes: 'Você é a Bia.', ferramentas: [{ name: 'x' }])

    expect(mensagem[:type]).to eq('session.update')
    expect(mensagem[:session]).to include(type: 'realtime', instructions: 'Você é a Bia.', tools: [{ name: 'x' }])
    expect(mensagem.dig(:session, :audio, :input, :format)).to eq(type: 'audio/pcm', rate: 24_000)
  end
end
