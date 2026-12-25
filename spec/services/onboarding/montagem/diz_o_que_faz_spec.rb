require 'rails_helper'

# #4087: a frase com um CNPJ ou um site que não abriu conta o que a empresa faz? A IA é dublada.
RSpec.describe Onboarding::Montagem::DizOQueFaz do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::ResponsesClient) }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
  end

  [true, false].each do |diz|
    it "devolve o que o modelo entendeu (#{diz}), com a frase só como dado", :aggregate_failures do
      allow(client).to receive(:create).and_return({ text: { diz: diz }.to_json })

      expect(described_class.new(account: account, resposta: 'Meu CNPJ é 81.403.412/0001-74').perform).to be(diz)
      expect(client).to have_received(:create)
        .with(hash_including(instructions: described_class::INSTRUCOES, input: { resposta: 'Meu CNPJ é 81.403.412/0001-74' }.to_json))
    end
  end

  it 'sem IA, a pergunta volta' do
    allow(client).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'fora do ar')

    expect(described_class.new(account: account, resposta: 'Vendo pneu').perform).to be(false)
  end
end
