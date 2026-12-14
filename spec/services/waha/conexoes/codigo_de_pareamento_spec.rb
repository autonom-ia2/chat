require 'rails_helper'

# #3407 E13 — conectar com um código em vez do QR Code, só quando a tela da pessoa mostraria o QR Code.
describe Waha::Conexoes::CodigoDePareamento do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:numero) { '5511900000001' }
  let!(:caixa) { caixa_waha(account) }

  before { conferir! }

  def codigo(membro: false)
    described_class.new(Inbox.find(caixa.id), membro: membro).pedir!
  end

  it 'esperando a leitura: o código é do número da caixa' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    allow(motor).to receive(:request_pairing_code).and_call_original

    expect(codigo).to eq('COD-0001')
    expect(motor).to have_received(:request_pairing_code).with(numero, phone: numero)
  end

  it 'conectada ou ligando: não gera código' do
    %w[WORKING STARTING].each do |status|
      motor.mudar!(numero, status)
      expect { codigo }.to raise_error(described_class::Recusa, 'not_awaiting_scan')
    end
    expect(motor.chamadas).not_to include(:request_pairing_code)
  end

  it 'caixa cujo nome de sessão não é um número: não há número para o código' do
    caixa.channel.update!(additional_attributes: caixa.channel.additional_attributes.merge('session' => 'loja-centro'))

    expect { codigo }.to raise_error(described_class::Recusa, 'no_phone')
  end

  it 'um membro está reconectando: quem gerencia não gera código por cima do pedido dele' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    Waha::Conexoes::Reconexao.new(Inbox.find(caixa.id)).pedir!(membro_da(caixa))

    expect { codigo }.to raise_error(described_class::Recusa, 'not_awaiting_scan')
    expect(codigo(membro: true)).to eq('COD-0001')
  end

  it 'o motor respondeu sem código: a tela diz que não deu' do
    motor.mudar!(numero, 'SCAN_QR_CODE', login: nil)
    allow(motor).to receive(:request_pairing_code).and_return({})

    expect { codigo }.to raise_error(described_class::Recusa, 'code_failed')
  end
end
