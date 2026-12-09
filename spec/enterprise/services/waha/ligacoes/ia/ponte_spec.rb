require 'rails_helper'

# #3530 — o endereço da OpenAI é da conta: recusado pela trava, a ponte não abre conexão nenhuma, e a chave não sai.
describe Waha::Ligacoes::Ia::Ponte do
  let(:ponte) { described_class.new('call_id' => 1, 'agent_id' => 2) }

  before { allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) }

  def abrir_com(api_base)
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste', api_base: api_base })
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.send(:abrir_sessao)
  end

  it 'endereço interno: recusa antes de conectar e a chave não é enviada a lugar nenhum' do
    expect { abrir_com('https://169.254.169.254') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end

  it 'endereço sem TLS: recusa antes de conectar' do
    expect { abrir_com('http://api.openai.com') }.to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end
end
