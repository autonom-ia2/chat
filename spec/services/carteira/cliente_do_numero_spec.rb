require 'rails_helper'

# #4030 — o cliente se confirma pelo número de onde escreve: o CPF e mais um dado. Os dados são fictícios.
RSpec.describe Carteira::ClienteDoNumero, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:conversa) { create(:conversation, account: account) }
  let(:cpf) { '10020030088' }
  let(:cliente) { described_class.new(account, conversa.contact_inbox) }

  before do
    create(:carteira_apolice, account: account, dono_documento: cpf, segurado_nascimento: '1985-03-10', placa: 'ABC1D23')
    escreve('Meu CPF é 100.200.300-88, e o da minha esposa é 400.500.600-07')
  end

  def escreve(texto, conversation = conversa)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: texto)
  end

  def guardada
    Carteira::Confirmacao.find_by(contact_inbox_id: conversa.contact_inbox_id)
  end

  it 'confirma com o nascimento ou com a placa, como a pessoa escreve, e o número fica reconhecido' do
    expect(cliente.documento).to be_nil
    expect(cliente.confirmar(cpf: '100.200.300-88', placa: 'abc-1d23')).to eq(:confirmado)
    expect(cliente.documento).to eq(cpf)

    outra = create(:conversation, account: account)
    escreve('10020030088', outra)
    outro = described_class.new(account, outra.contact_inbox)
    expect(outro.confirmar(cpf: cpf, nascimento: '1985-03-10')).to eq(:confirmado)
  end

  it 'o CPF que já vale para o número não pede o segundo dado de novo, e o de outra pessoa pede' do
    cliente.confirmar(cpf: cpf, placa: 'ABC1D23')

    expect(cliente.confirmar(cpf: cpf)).to eq(:confirmado)
    expect(cliente.confirmar(cpf: '40050060007')).to eq(:falta_dado)
  end

  it 'o CNPJ, o CPF errado e o dado que falta ou está fora da forma não contam como tentativa' do
    expect(cliente.confirmar(cpf: '10020030000', placa: 'ABC1D23')).to eq(:cpf_invalido)
    expect(cliente.confirmar(cpf: '11.222.333/0001-81', placa: 'ABC1D23')).to eq(:empresa)
    expect(cliente.confirmar(cpf: cpf)).to eq(:falta_dado)
    expect(cliente.confirmar(cpf: cpf, nascimento: '10 de março', placa: '12')).to eq(:dado_invalido)
    expect(guardada).to be_nil
  end

  it 'responde o mesmo para o dado errado, o CPF sem seguro e o seguro de outra conta' do
    create(:carteira_apolice, dono_documento: '40050060007', placa: 'XYZ9A87')

    expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.confirmar(cpf: '40050060007', placa: 'XYZ9A87')).to eq(:nao_bateu)
    expect(cliente.documento).to be_nil
  end

  it 'para de conferir depois de três erros, e volta no dia seguinte' do
    expect(cliente.bloqueado?).to be(false)
    3.times { expect(cliente.confirmar(cpf: cpf, placa: 'XYZ9A87')).to eq(:nao_bateu) }
    expect(cliente.bloqueado?).to be(true)
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:muitas_tentativas)

    travel(25.hours)
    expect(cliente.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
    expect(guardada).to have_attributes(erros: 0, errou_em: nil)
  end

  it 'só aceita o CPF que este número escreveu, em texto ou no que ele mandou de áudio e foto' do
    outra = create(:conversation, account: account, inbox: conversa.inbox, contact: conversa.contact)
    do_outro_numero = described_class.new(account, outra.contact_inbox)
    create(:message, account: account, inbox: outra.inbox, conversation: outra, message_type: :outgoing, content: cpf)
    expect(do_outro_numero.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:cpf_nao_escrito)

    audio = escreve(nil, outra).attachments.new(account_id: account.id, file_type: :audio, meta: { 'transcribed_text' => 'é 100 200 300 88' })
    audio.file.attach(io: StringIO.new('audio'), filename: 'audio.ogg', content_type: 'audio/ogg')
    audio.save!
    expect(described_class.new(account, outra.contact_inbox).confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
  end

  describe 'por quanto tempo vale' do
    before { cliente.confirmar(cpf: cpf, placa: 'ABC1D23') }

    it 'segue valendo para quem continua conversando, mesmo sem falar de seguro' do
      3.times do
        travel(60.days)
        escreve('Oi')
      end

      expect(described_class.new(account, conversa.contact_inbox).documento).to eq(cpf)
    end

    it 'deixa de valer depois de 90 dias sem mensagem do cliente, e o CPF antigo da conversa não serve' do
      travel(91.days)
      escreve('Oi, troquei de número faz pouco')
      depois = described_class.new(account, conversa.contact_inbox)
      expect(depois.documento).to be_nil
      expect(depois.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:cpf_nao_escrito)

      escreve(cpf)
      expect(depois.confirmar(cpf: cpf, placa: 'ABC1D23')).to eq(:confirmado)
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
