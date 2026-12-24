require 'rails_helper'

# #4010: o número que recebeu um aviso nosso nas últimas 24 horas.
RSpec.describe Crm::AvisoNoWhatsapp::Marca do
  let(:account) { create(:account) }
  let(:dados) { { 'caso' => 'direct_stopped', 'inbox_id' => 7 } }

  it 'reconhece a dona no celular e no oficial, com e sem o nono dígito', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)

    %w[5511987654321 551187654321].each do |numero|
      expect(described_class.de(conversa_pelo_celular(account, numero))).to eq(dados)
      expect(described_class.de(conversa_no_oficial(account, numero))).to eq(dados)
    end
  end

  it 'reconhece também quando ela deixou o número sem o nono dígito' do
    described_class.gravar(account.id, '+552197770000', 'caso' => 'summary')

    expect(described_class.de(conversa_pelo_celular(account, '5521997770000'))).to eq('caso' => 'summary')
  end

  it 'não vale para outro número, para outra conta nem sem conversa', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)

    expect(described_class.de(conversa_pelo_celular(account, '5511987654322'))).to be_nil
    expect(described_class.de(conversa_pelo_celular(create(:account), '5511987654321'))).to be_nil
    expect(described_class.de(nil)).to be_nil
  end

  # A regra da conta que extrai o telefone grava o que a pessoa disse. Dizer o número da dona não faz de ninguém a dona.
  describe 'com o telefone da dona dito na conversa e gravado na ficha' do
    before { described_class.gravar(account.id, '+5511987654321', dados) }

    def gravar_o_que_disse(conversation, trocar: false)
      campo = { chave: 'telefone', descricao: 'Telefone', destino: 'contato.telefone', trocar: trocar }
      regra = create(:autonomia_decisor, account: account, campos: [campo])
      Autonomia::Decisores::Aplicador.new(decisor: regra, conversation: conversation).aplicar({ 'telefone' => '+5511987654321' })
      expect(conversation.contact.reload.phone_number).to eq('+5511987654321')
    end

    it 'quem escondeu o número é cliente, no celular' do
      conversation = conversa_pelo_celular(account, nil)
      gravar_o_que_disse(conversation)

      expect(described_class.de(conversation.reload)).to be_nil
    end

    it 'quem escondeu o número é cliente, no oficial' do
      conversation = conversa_no_oficial(account, 'BR.1234567890')
      gravar_o_que_disse(conversation)

      expect(described_class.de(conversation.reload)).to be_nil
    end

    it 'quem tinha outro telefone e a regra trocou também é cliente', :aggregate_failures do
      cliente = create(:contact, account: account, phone_number: '+5511911112222')
      conversation = conversa_pelo_celular(account, '5511911112222', contact: cliente)
      gravar_o_que_disse(conversation, trocar: true)

      expect(described_class.de(conversation.reload)).to be_nil
    end
  end

  it 'acaba em 24 horas, e o número não fica escrito no Redis', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)
    chave = described_class.chave(account.id, '+5511987654321')

    expect(Redis::Alfred.ttl(chave)).to be_between(1, 24.hours.to_i)
    expect(chave).not_to include('87654321')
  end

  it 'com o Redis fora do ar, ninguém é reconhecido e nada falha', :aggregate_failures do
    da_dona = conversa_pelo_celular(account, '5511987654321')
    allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:setex).and_raise(Redis::CannotConnectError)

    expect { described_class.gravar(account.id, '+5511987654321', dados) }.not_to raise_error
    expect(described_class.de(da_dona)).to be_nil
  end
end
