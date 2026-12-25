require 'rails_helper'

# #4087: o que a pessoa diz enquanto conecta o WhatsApp. A IA é dublada.
RSpec.describe Onboarding::Conexao::Pedido do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::ResponsesClient) }

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
  end

  def pedir(resposta, pedido: 'Quero o oficial', oficial: true)
    allow(client).to receive(:create).and_return({ text: { 'numero' => '', 'fala' => 'Vamos lá.' }.merge(resposta).to_json })
    described_class.new(account: account, tela: 'qr', pedido: pedido, oficial: oficial).perform
  end

  it 'diz para onde a tela vai, e o pedido segue como dado' do
    expect(pedir({ 'ir' => 'oficial' })).to eq('ir' => 'oficial', 'numero' => '', 'fala' => 'Vamos lá.')
    expect(client).to have_received(:create) do |chamada|
      expect(chamada[:instructions]).to eq(described_class::INSTRUCOES)
      expect(JSON.parse(chamada[:input])).to include('tela' => 'qr', 'oficial' => true, 'pedido' => 'Quero o oficial')
    end
  end

  it 'sem o Facebook, o oficial segue por quem já tem o número na Meta ou na Twilio' do
    expect(pedir({ 'ir' => 'oficial' }, oficial: false)['ir']).to eq('dados')
  end

  it 'sem IA, a tela fica onde está e pede de novo' do
    allow(client).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'fora do ar')

    expect(described_class.new(account: account, tela: 'qr', pedido: 'Oi', oficial: true).perform)
      .to eq('ir' => 'fica', 'numero' => '', 'fala' => nil)
  end
end
