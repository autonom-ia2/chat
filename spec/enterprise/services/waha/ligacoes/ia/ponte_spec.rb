require 'rails_helper'

# #3530 — o endereço da OpenAI é da conta: recusado pela trava, a ponte não abre conexão nenhuma, e a chave não sai.
describe Waha::Ligacoes::Ia::Ponte do
  let(:ponte) { described_class.new('call_id' => 1, 'agent_id' => 2) }

  before { allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) }

  def abrir_com(api_base, motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Realtime)
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste', api_base: api_base },
                                                           motor_de_voz: motor_de_voz)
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

  # #3659 — o motor de voz é o da ligação: com o GPT-Live, a mesma trava vale antes de conectar.
  it 'no GPT-Live, o endereço interno também é recusado antes de conectar' do
    expect { abrir_com('https://169.254.169.254', motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Live) }
      .to raise_error(Crm::Ai::ApiBaseGuard::BlockedError)
    expect(Waha::Ligacoes::Ia::Conexao).not_to have_received(:abrir)
  end

  it 'abre a sessão no motor de voz da ligação' do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).and_return('https://api.openai.com')
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, chave: { api_key: 'chave-de-teste' },
                                                           motor_de_voz: Waha::Ligacoes::Ia::MotorDeVoz::Live)
    ponte.instance_variable_set(:@ligacao, ligacao)

    expect(ponte.send(:abrir_voz, ligacao.chave)).to be_a(Waha::Ligacoes::Ia::MotorDeVoz::Live)
    expect(Waha::Ligacoes::Ia::Conexao).to have_received(:abrir)
      .with('wss://api.openai.com/v1/live/sessions', cabecalhos: [['authorization', 'Bearer chave-de-teste']])
  end
end
