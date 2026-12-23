require 'rails_helper'

# #4010: o que uma resposta da atendente contou da pessoa.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Registrar do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:sale) { Crm::MetaAdsCommentSale.find_by(care: care, conversation: conversation) }

  def dela(texto)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto)
  end

  def registrar(message, passagem: false, **campos)
    described_class.new(conversation: conversation, care: care, message: message).call(campos, passagem: passagem)
  end

  it 'nada a guardar: nenhuma linha' do
    expect(registrar(dela('Oi'), quer_comprar: false, whatsapp: nil, melhor_horario: '')).to have_attributes(sale: nil, avisos: [])
    expect(sale).to be_nil
  end

  it 'quis comprar: guarda a hora e a mensagem, e pede um aviso' do
    message = dela('Quero!')

    expect(registrar(message, quer_comprar: true).avisos).to eq(['wants'])
    expect(sale).to have_attributes(wants_message_id: message.id, wants_at: be_present, declined_at: nil)
  end

  it 'refazer o turno, ou seguir querendo, não duplica, não avisa de novo e não muda a primeira hora', :aggregate_failures do
    message = dela('Quero!')
    registrar(message, quer_comprar: true)
    primeira = sale.wants_at

    travel_to(5.minutes.from_now) do
      expect(registrar(message, quer_comprar: true).avisos).to eq([])
      expect(registrar(dela('Quero mesmo'), quer_comprar: true).avisos).to eq([])
    end

    expect(Crm::MetaAdsCommentSale.where(care: care).count).to eq(1)
    expect(sale.reload).to have_attributes(wants_at: primeira, wants_message_id: conversation.messages.incoming.maximum(:id))
  end

  it 'voltou a querer um dia depois: é outro interesse, e espera a dona de novo' do
    registrar(dela('Quero!'), quer_comprar: true)
    sale.update!(alerted_at: Time.current, contacted_at: Time.current)

    travel_to(25.hours.from_now) { expect(registrar(dela('Ainda quero'), quer_comprar: true).avisos).to eq(['wants']) }

    expect(sale.reload).to have_attributes(alerted_at: nil, contacted_at: nil)
  end

  it 'a última fala manda: "não" tira da espera, e "quero" depois põe de volta', :aggregate_failures do
    registrar(dela('Quero!'), quer_comprar: true)

    expect(registrar(dela('Melhor não'), disse_nao: true).avisos).to eq([])
    expect(sale.reload).to have_attributes(wants_at: nil, wants_message_id: nil, declined_at: be_present)

    expect(registrar(dela('Pensei melhor, quero'), quer_comprar: true).avisos).to eq(['wants'])
    expect(sale.reload).to have_attributes(wants_at: be_present, declined_at: nil)
  end

  it 'refazer um turno antigo não desfaz o que a pessoa disse depois', :aggregate_failures do
    quero = dela('Quero!')
    registrar(quero, quer_comprar: true)
    nao = dela('Melhor não')
    registrar(nao, disse_nao: true)

    expect(registrar(quero, quer_comprar: true).avisos).to eq([])
    expect(sale.reload).to have_attributes(wants_at: nil, declined_at: be_present)

    registrar(dela('Pensei melhor, quero'), quer_comprar: true)
    registrar(nao, disse_nao: true)
    expect(sale.reload).to have_attributes(wants_at: be_present, declined_at: nil)
  end

  it 'o "não" que termina depois do "quero" seguinte não apaga a compra', :aggregate_failures do
    primeiro, nao, segundo = ['Quero!', 'Melhor não', 'Quero sim'].map { |texto| dela(texto) }

    expect([primeiro, segundo].map { |message| registrar(message, quer_comprar: true).avisos }).to eq([['wants'], []])
    registrar(nao, disse_nao: true)

    expect(sale).to have_attributes(wants_message_id: segundo.id, wants_at: be_present, declined_at: nil)
  end

  it 'o "não" atrasado tira o "quero" de antes e deixa a pergunta de preço de depois', :aggregate_failures do
    quero, nao, preco = ['Quero!', 'Melhor não', 'E quanto custa o avançado?'].map { |texto| dela(texto) }
    registrar(quero, quer_comprar: true)
    registrar(preco, perguntou_preco_que_nao_sei: true)
    registrar(nao, disse_nao: true)

    expect(sale).to have_attributes(wants_at: nil, wants_message_id: nil, price_message_id: preco.id, declined_at: nil)
  end

  it 'o "quero" refeito depois do "não" atrasado não volta, nem avisa', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    quero, nao, preco = ['Quero!', 'Melhor não', 'E quanto custa o avançado?'].map { |texto| dela(texto) }
    registrar(quero, quer_comprar: true)
    registrar(preco, perguntou_preco_que_nao_sei: true)
    registrar(nao, disse_nao: true)

    expect(registrar(quero, quer_comprar: true).avisos).to eq([])
    expect(sale.reload).to have_attributes(wants_at: nil, price_message_id: preco.id)
  end

  it 'perguntou um preço que ela não sabe: guarda a pergunta e pede o aviso dela' do
    message = dela('Quanto custa o avançado?')

    expect(registrar(message, perguntou_preco_que_nao_sei: true).avisos).to eq(['price'])
    expect(sale).to have_attributes(price_message_id: message.id, price_asked_at: be_present, wants_at: nil)
  end

  it 'no turno que passa a conversa para a equipe, nunca é compra', :aggregate_failures do
    expect(registrar(dela('Vocês me cobraram errado!'), passagem: true, quer_comprar: true).avisos).to eq([])
    expect(sale).to be_nil
  end

  it 'outro turno criou a linha ao mesmo tempo: usa a dele' do
    dele = create(:crm_meta_ads_comment_sale, account: account, care: care, conversation: conversation)
    vezes = 0
    allow(Crm::MetaAdsCommentSale).to receive(:find_by).and_wrap_original do |original, *args|
      (vezes += 1) == 1 ? nil : original.call(*args)
    end

    expect(registrar(dela('Quero!'), quer_comprar: true).sale).to eq(dele)
  end

  it 'a oferta só é marcada quando sai' do
    message = dela('Oi')
    registrar(message, melhor_horario: 'de manhã')
    expect(sale).to have_attributes(offered_at: nil, best_time: 'de manhã')

    described_class.new(conversation: conversation, care: care, message: message).ofereceu!
    expect(sale.reload.offered_at).to be_present
  end

  describe 'o WhatsApp' do
    {
      'com espaço e traço' => ['é (11) 98765-4321', '(11) 98765-4321', '+5511987654321'],
      'com o 55 que o modelo pôs' => ['11 98765 4321', '+55 11 98765-4321', '+5511987654321'],
      'de fora, com o código do país' => ['+351 912 345 678', '+351912345678', '+351912345678']
    }.each do |caso, (escrito, lido, guardado)|
      it "entra #{caso}" do
        expect(registrar(dela(escrito), whatsapp: lido).numero_recusado).to be(false)
        expect(sale.phone).to eq(guardado)
      end
    end

    it 'entra quando o DDD e o número vieram em mensagens seguidas' do
      dela('meu ddd é 11')

      registrar(dela('98765-4321'), whatsapp: '11987654321')

      expect(sale.phone).to eq('+5511987654321')
    end

    it 'a correção dela não é desfeita por um turno antigo, nem no horário', :aggregate_failures do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      errado = dela('11 98765-4321, de manhã')
      certo = dela('WhatsApp:11 91234-5678, à tarde')
      registrar(certo, whatsapp: '11912345678', melhor_horario: 'à tarde')
      registrar(errado, whatsapp: '11987654321', melhor_horario: 'de manhã')
      expect(sale).to have_attributes(phone: '+5511912345678', best_time: 'à tarde')

      registrar(dela('melhor no 11 98765-4321'), whatsapp: '11987654321')
      expect(sale.reload.phone).to eq('+5511987654321')
    end

    it 'a correção vale mesmo com outra mensagem depois dela e outra gravação no meio', :aggregate_failures do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      errado, certo, = ['11 98765-4321, de manhã', 'é 11 91234-5678, à tarde', 'obrigada'].map { |texto| dela(texto) }
      registrar(errado, whatsapp: '11987654321', melhor_horario: 'de manhã')
      described_class.new(conversation: conversation, care: care, message: errado).ofereceu!

      registrar(certo, whatsapp: '11912345678', melhor_horario: 'à tarde')

      expect(sale).to have_attributes(phone: '+5511912345678', best_time: 'à tarde')
    end

    it 'não entra o que ela não escreveu nem o que não vale, e o que já estava fica', :aggregate_failures do
      registrar(dela('11 98765-4321'), whatsapp: '11987654321')

      expect(registrar(dela('me chama lá'), whatsapp: '11912345678').numero_recusado).to be(true)
      expect(registrar(dela('é 12345'), whatsapp: '12345').numero_recusado).to be(true)
      expect(sale.reload.phone).to eq('+5511987654321')
    end

    it 'sem o DDD, ou no meio de outro número, não entra', :aggregate_failures do
      expect(registrar(dela('99999-1234'), whatsapp: '55999991234').numero_recusado).to be(true)
      expect(registrar(dela('pedido 4411987654321'), whatsapp: '11987654321').numero_recusado).to be(true)
      expect(registrar(dela('11unidades987654321'), whatsapp: '11987654321').numero_recusado).to be(true)
      dela('quero 11 unidades')
      expect(registrar(dela('meu WhatsApp é 98765-4321'), whatsapp: '11987654321').numero_recusado).to be(true)
      expect(registrar(dela('55 99999-1234'), whatsapp: '55999991234').sale.phone).to eq('+5555999991234')
    end

    it 'não vale o número que só a equipe escreveu' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: '11 98765-4321')

      expect(registrar(dela('ok'), whatsapp: '11987654321').numero_recusado).to be(true)
    end

    it 'nem a fala nem o número vão ao log', :aggregate_failures do
      linhas = []
      allow(Rails.logger).to receive(:info) { |linha| linhas << linha.to_s }

      registrar(dela('Quero! 11 98765-4321'), quer_comprar: true, whatsapp: '11987654321')

      expect(linhas.join).to include('venda sale=')
      %w[98765 Quero].each { |dela| expect(linhas.join).not_to include(dela) }
    end
  end
end
