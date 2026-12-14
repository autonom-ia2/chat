require 'rails_helper'

RSpec.describe Autonomia::Agents::RetrievalQuery do
  let(:account) { create(:account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.', config: {})
  end
  let(:history) do
    [{ role: 'user', content: 'trincou meu para-brisa, vcs trocam?' },
     { role: 'assistant', content: 'Troco sim, com a assistência de vidros.' }]
  end

  describe '#call' do
    it 'searches with the message and the rewritten question when there is a conversation before' do
      allow(described_class).to receive(:reescrever).and_return('a assistência de vidros cobre o retrovisor?')

      expect(described_class.new(agent: agent, query: 'e o retrovisor?', history: history).call)
        .to eq(['e o retrovisor?', 'a assistência de vidros cobre o retrovisor?'])
      expect(described_class).to have_received(:reescrever)
        .with(agent: agent, conversa: history, mensagem: 'e o retrovisor?')
    end

    it 'keeps the message and makes no call on the first turn' do
      expect(described_class.new(agent: agent, query: 'quanto custa?').call).to eq(['quanto custa?'])
      expect(described_class).not_to have_received(:reescrever)
    end

    it 'makes no call for an agent without a knowledge base' do
      agent.update!(config: { 'with_knowledge' => false })

      expect(described_class.new(agent: agent, query: 'e o retrovisor?', history: history).call).to eq(['e o retrovisor?'])
      expect(described_class).not_to have_received(:reescrever)
    end

    it 'keeps only the message when the rewrite gives nothing or gives it back as it came' do
      expect(described_class.new(agent: agent, query: 'e o retrovisor?', history: history).call).to eq(['e o retrovisor?'])

      allow(described_class).to receive(:reescrever).and_return('e o retrovisor?')
      expect(described_class.new(agent: agent, query: 'e o retrovisor?', history: history).call).to eq(['e o retrovisor?'])
    end

    it 'sends only the last messages, each one bounded, and never the system or tool turns' do
      allow(described_class).to receive(:reescrever).and_return('x')
      longa = "começo #{'a' * 1_000} fim?"
      turns = Array.new(described_class::MENSAGENS + 2) { |indice| { role: 'user', content: "pergunta #{indice}" } } +
              [{ role: 'system', content: 'regra' }, { role: 'assistant', content: longa }]

      described_class.new(agent: agent, query: '3', history: turns).call

      expect(described_class).to have_received(:reescrever) do |conversa:, **|
        expect(conversa.size).to eq(described_class::MENSAGENS)
        expect(conversa.pluck(:role)).not_to include('system')
        expect(conversa.last[:content]).to start_with('começo').and end_with('fim?')
        expect(conversa.last[:content].length).to be < described_class::CARACTERES + 10
      end
    end
  end

  describe '.reescrever', :reescrita_da_busca do
    let(:client) { instance_double(Crm::Ai::ResponsesClient) }

    before do
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
    end

    def reescrever
      described_class.reescrever(agent: agent, conversa: history, mensagem: 'e o retrovisor?')
    end

    it 'asks the small model with the conversation as data and a short deadline' do
      allow(client).to receive(:create).and_return(text: { pergunta: 'a assistência de vidros cobre o retrovisor?' }.to_json)

      expect(reescrever).to eq('a assistência de vidros cobre o retrovisor?')
      expect(Crm::Ai::ResponsesClient).to have_received(:new)
        .with(hash_including(feature: described_class::FEATURE, account: account, max_retries: 0, log_so_tipo_e_status: true))
      expect(client).to have_received(:create) do |model:, input:, timeout:, total_timeout:, **|
        expect(model).to eq(described_class::MODELO)
        expect([timeout, total_timeout]).to eq([described_class::PRAZO_S, described_class::PRAZO_S])
        expect(input.to_json).to include('trincou meu para-brisa').and include('e o retrovisor?')
      end
    end

    it 'falls back to the raw message and logs the count without the text when the model fails' do
      allow(client).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('network_timeout', rede: true, tempo_esgotado: true))
      allow(Rails.logger).to receive(:warn)

      expect(reescrever).to be_nil
      expect(Rails.logger).to have_received(:warn).with(include('[autonomia][pergunta_da_busca] mensagem_crua'))
      expect(Rails.logger).not_to have_received(:warn).with(include('retrovisor'))
    end

    it 'falls back when the answer is not the expected shape' do
      allow(client).to receive(:create).and_return(text: '["solto"]')

      expect(reescrever).to be_nil
    end

    it 'falls back when the rewrite is longer than a search question' do
      allow(client).to receive(:create).and_return(text: { pergunta: 'a' * (described_class::LIMITE_DA_PERGUNTA + 1) }.to_json)

      expect(reescrever).to be_nil
    end

    it 'makes no call without the account key' do
      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))

      expect(reescrever).to be_nil
      expect(Crm::Ai::ResponsesClient).not_to have_received(:new)
    end
  end
end
