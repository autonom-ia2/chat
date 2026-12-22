require 'rails_helper'

# #4030 — o cliente se confirma pelo número de onde escreve: o CPF e mais um dado. Os dados são fictícios.
RSpec.describe Carteira::ClienteDoNumero, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:conversa) { create(:conversation, account: account) }
  let(:cpf) { '10020030088' }
  let(:cliente) { described_class.new(account, conversa.contact_inbox) }

  before do
    create(:carteira_apolice, account: account, dono_documento: cpf, segurado_nascimento: '1985-03-10', placa: 'ABC1D23')
  end

  def guardada
    Carteira::Confirmacao.find_by(contact_inbox_id: conversa.contact_inbox_id)
  end

  it 'confirma com o nascimento ou com a placa, como a pessoa escreve, e o número fica reconhecido' do
    expect(cliente.documento).to be_nil
    expect(cliente.confirmar(cpf: '100.200.300-88', placa: 'abc-1d23')).to eq(:confirmado)
    expect(cliente.documento).to eq(cpf)

    outro = described_class.new(account, create(:conversation, account: account).contact_inbox)
    expect(outro.confirmar(cpf: cpf, nascimento: '1985-03-10')).to eq(:confirmado)
  end

  it 'o CPF que já vale para o número não pede o segundo dado de novo, e o de outra pessoa pede' do
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(cliente.confirmar(cpf: cpf)).to eq(:confirmado)
    expect(cliente.confirmar(cpf: '40050060007')).to eq(:falta_dado)
  end

  it 'o CPF errado e o dado que falta ou está fora da forma não contam como tentativa' do
    expect(cliente.confirmar(cpf: '10020030000', placa: 'ABC1D23')).to eq(:cpf_invalido)
    expect(cliente.confirmar(cpf: '11.222.333/0001-81', placa: 'ABC1D23')).to eq(:cpf_invalido)
    expect(cliente.confirmar(cpf: cpf)).to eq(:falta_dado)
    expect(cliente.confirmar(cpf: cpf, nascimento: '10 de março', placa: '12')).to eq(:falta_dado)
    expect(guardada).to be_nil
  end

  it 'responde o mesmo para o dado errado, o CPF sem seguro e o seguro de outra conta' do
    create(:carteira_apolice, dono_documento: '40050060007', placa: 'XYZ9A87')

    expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.confirmar(cpf: '40050060007', placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.documento).to be_nil
  end

  it 'para de conferir depois de três erros, e volta no dia seguinte' do
    3.times { expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu) }
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:muitas_tentativas)

    travel(25.hours)
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
    expect(guardada).to have_attributes(erros: 0, errou_em: nil)
  end

  describe 'por quanto tempo vale' do
    def cliente_escreve
      create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming)
    end

    before { cliente.confirmar(cpf: cpf, placa: 'ABC1D23') }

    it 'segue valendo para quem continua conversando, mesmo sem falar de seguro' do
      3.times do
        travel(60.days)
        cliente_escreve
      end

      expect(cliente.documento).to eq(cpf)
    end

    it 'deixa de valer depois de 90 dias sem mensagem do cliente' do
      travel(91.days)
      cliente_escreve

      expect(cliente.documento).to be_nil
    end
  end

  it 'juntar as fichas não passa a confirmação de um número para o outro' do
    outra = create(:conversation, account: account, inbox: conversa.inbox)
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')
    ContactMergeAction.new(account: account, base_contact: outra.contact, mergee_contact: conversa.contact).perform

    expect(cliente.documento).to eq(cpf)
    expect(described_class.new(account, outra.contact_inbox).documento).to be_nil
  end

  it 'o CPF não aparece no inspect nem no JSON' do
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(guardada.inspect + guardada.to_json).not_to include(cpf)
  end
end
