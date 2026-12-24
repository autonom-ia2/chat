require 'rails_helper'

# #4010: o número que recebeu um aviso nosso nas últimas 24 horas.
RSpec.describe Crm::AvisoNoWhatsapp::Marca do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, phone_number: '+5511987654321') }
  let(:dados) { { 'caso' => 'direct_stopped', 'inbox_id' => 7 } }

  def contato(phone, conta: account) = build(:contact, account: conta, phone_number: phone)

  it 'reconhece o número com e sem o nono dígito, nos dois sentidos', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)
    expect(described_class.de(contact)).to eq(dados)
    expect(described_class.de(contato('+551187654321'))).to eq(dados)

    described_class.gravar(account.id, '+552197770000', 'caso' => 'summary')
    expect(described_class.de(contato('+5521997770000'))).to eq('caso' => 'summary')
  end

  it 'não vale para outro número, para outra conta nem para quem não tem telefone', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)

    expect(described_class.de(contato('+5511987654322'))).to be_nil
    expect(described_class.de(contato('+5511987654321', conta: create(:account)))).to be_nil
    expect(described_class.de(contato(nil))).to be_nil
    expect(described_class.de(nil)).to be_nil
  end

  it 'acaba em 24 horas, e o número não fica escrito no Redis', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)
    chave = described_class.chave(account.id, '+5511987654321')

    expect(Redis::Alfred.ttl(chave)).to be_between(1, 24.hours.to_i)
    expect(chave).not_to include('87654321')
  end

  it 'com o Redis fora do ar, ninguém é reconhecido e nada falha', :aggregate_failures do
    allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:setex).and_raise(Redis::CannotConnectError)

    expect { described_class.gravar(account.id, '+5511987654321', dados) }.not_to raise_error
    expect(described_class.de(contact)).to be_nil
  end
end
