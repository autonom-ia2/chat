require 'rails_helper'

# #4010: o número que recebeu um aviso nosso nas últimas 24 horas.
RSpec.describe Crm::AvisoNoWhatsapp::Marca do
  let(:account) { create(:account) }
  let(:dados) { { 'caso' => 'direct_stopped', 'inbox_id' => 7 } }

  def guardados(conversation) = described_class.de(conversation).map { |aviso| aviso.except('em') }

  it 'reconhece a dona no celular e no oficial, com e sem o nono dígito', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)

    %w[5511987654321 551187654321].each do |numero|
      expect(guardados(conversa_pelo_celular(account, numero))).to eq([dados])
      expect(guardados(conversa_no_oficial(account, numero))).to eq([dados])
    end
  end

  it 'reconhece também quando ela deixou o número sem o nono dígito' do
    described_class.gravar(account.id, '+552197770000', 'caso' => 'summary')

    expect(guardados(conversa_pelo_celular(account, '5521997770000'))).to eq([{ 'caso' => 'summary' }])
  end

  it 'não vale para outro número, para outra conta nem sem conversa', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)

    expect(described_class.de(conversa_pelo_celular(account, '5511987654322'))).to eq([])
    expect(described_class.de(conversa_pelo_celular(create(:account), '5511987654321'))).to eq([])
    expect(described_class.de(nil)).to eq([])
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

      expect(described_class.de(conversation.reload)).to eq([])
    end

    it 'quem escondeu o número é cliente, no oficial' do
      conversation = conversa_no_oficial(account, 'BR.1234567890')
      gravar_o_que_disse(conversation)

      expect(described_class.de(conversation.reload)).to eq([])
    end

    it 'quem tinha outro telefone e a regra trocou também é cliente', :aggregate_failures do
      cliente = create(:contact, account: account, phone_number: '+5511911112222')
      conversation = conversa_pelo_celular(account, '5511911112222', contact: cliente)
      gravar_o_que_disse(conversation, trocar: true)

      expect(described_class.de(conversation.reload)).to eq([])
    end
  end

  it 'acaba em 24 horas, e o número não fica escrito no Redis', :aggregate_failures do
    described_class.gravar(account.id, '+5511987654321', dados)
    chave = described_class.chave(account.id, '+5511987654321')

    expect(Redis::Alfred.ttl(chave)).to be_between(1, 24.hours.to_i)
    expect(chave).not_to include('87654321')
  end

  describe 'com mais de um aviso' do
    let(:da_dona) { conversa_pelo_celular(account, '5511987654321') }

    def avisar(caso, conversa = nil, atras: 0.minutes)
      travel_to(atras.ago) { described_class.gravar(account.id, '+5511987654321', { 'caso' => caso, 'conversation_id' => conversa }.compact) }
    end

    before { freeze_time }

    it 'vêm do mais novo para o mais antigo, no máximo cinco', :aggregate_failures do
      (1..7).each { |n| avisar('wants', n, atras: (10 - n).minutes) }

      expect(described_class.de(da_dona).pluck('conversation_id')).to eq([7, 6, 5, 4, 3])
      expect(Redis::Alfred.with { |redis| redis.hlen(described_class.chave(account.id, '+5511987654321')) }).to eq(5)
    end

    it 'dois da mesma conversa contam como um, o mais novo' do
      avisar('price', 1, atras: 30.minutes)
      avisar('wants', 2, atras: 20.minutes)
      avisar('wants', 1, atras: 10.minutes)

      expect(guardados(da_dona)).to eq([{ 'caso' => 'wants', 'conversation_id' => 1 }, { 'caso' => 'wants', 'conversation_id' => 2 }])
    end

    it 'o resumo e o alerta dos Anúncios contam como um, o mais novo' do
      avisar('summary', atras: 3.hours)
      avisar('wants', 1, atras: 2.hours)
      avisar('alert', atras: 1.hour)

      expect(guardados(da_dona)).to eq([{ 'caso' => 'alert' }, { 'caso' => 'wants', 'conversation_id' => 1 }])
    end

    it 'cada um vale 24 horas, e o novo não estica a vida do antigo' do
      avisar('wants', 1, atras: 25.hours)
      avisar('summary', atras: 23.hours)
      avisar('wants', 2)

      expect(guardados(da_dona)).to eq([{ 'caso' => 'wants', 'conversation_id' => 2 }, { 'caso' => 'summary' }])
    end
  end

  it 'com o Redis fora do ar, ninguém é reconhecido e nada falha', :aggregate_failures do
    da_dona = conversa_pelo_celular(account, '5511987654321')
    allow(Redis::Alfred).to receive(:with).and_raise(Redis::CannotConnectError)

    expect { described_class.gravar(account.id, '+5511987654321', dados) }.not_to raise_error
    expect(described_class.de(da_dona)).to eq([])
  end
end
