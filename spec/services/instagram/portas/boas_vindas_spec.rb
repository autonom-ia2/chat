require 'rails_helper'

# A mensagem de quem chega pelo link do Direct (#4012): uma por pessoa a cada 24 horas, e nunca por cima da equipe.
RSpec.describe Instagram::Portas::BoasVindas do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:porta) { create(:instagram_porta, :link, account: account, inbox: inbox) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:enviadas) { conversation.messages.template }

  before { account.enable_features!('instagram_portas_de_entrada') }

  def mandar!
    described_class.new(porta, conversation).mandar!
  end

  # A mensagem gravada dispara os modelos automáticos sozinha, como no webhook.
  def chega(conversa = conversation, marca: porta.id)
    create(:message, account: account, inbox: inbox, conversation: conversa, sender: conversa.contact,
                     additional_attributes: marca ? { described_class::MARCA => marca } : {})
  end

  def responde(**campos)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, **campos)
  end

  it 'uma vez a cada 24 horas, mesmo que a conversa tenha sido encerrada', :aggregate_failures do
    2.times { expect(mandar!).to be(true) }
    expect(enviadas.sole).to have_attributes(content: porta.mensagem, sender: nil)

    outra = create(:conversation, account: account, inbox: inbox, contact: conversation.contact, contact_inbox: conversation.contact_inbox)
    described_class.new(porta, outra).mandar!
    expect(outra.messages.template).to be_empty

    travel_to(25.hours.from_now) { mandar! }
    expect(enviadas.count).to eq(2)
  end

  it 'com a equipe conversando não sai; o envio automático não é a equipe', :aggregate_failures do
    responde(sender: create(:user, account: account), content_attributes: { 'crm_follow_up_id' => 1 })
    mandar!
    expect(enviadas.count).to eq(1)

    enviadas.destroy_all
    responde(sender: create(:user, account: account))
    mandar!
    expect(enviadas.reload).to be_empty
  end

  it 'quem a conta marcou como pessoa próxima não recebe' do
    allow(Contacts::Ficha).to receive(:de).and_return(instance_double(Contacts::Ficha, proxima?: true))
    mandar!

    expect(enviadas).to be_empty
  end

  it 'desligada, não cuida da saudação', :aggregate_failures do
    porta.update!(ligada: false)

    expect(mandar!).to be(false)
    expect(enviadas).to be_empty
  end

  it 'conta pessoas que conversaram, e não vezes nem cliques', :aggregate_failures do
    mandar!
    expect(porta.reload.chegadas_count).to eq(0)

    2.times { chega }
    chega(marca: nil)
    chega(create(:conversation, account: account, inbox: inbox))
    expect(porta.reload.chegadas_count).to eq(2)
  end

  it 'a porta de outra caixa não vale aqui' do
    outra = create(:instagram_porta, :link, account: account)

    expect { chega(marca: outra.id) }.not_to(change { [enviadas.count, outra.reload.chegadas_count] })
  end

  it 'o texto pronto acompanha quem responde; o do dono fica', :aggregate_failures do
    com_agente = instance_double(Instagram::Portas::QuemResponde, nome: 'Clara')
    porta.update!(mensagem: described_class.pronta(inbox))
    expect(described_class.texto(porta)).to include('Alguém da equipe')
    expect(described_class.texto(porta, com_agente)).to include('Já vou te ajudar')

    # A conta mudou de idioma: o texto que ninguém mexeu muda junto.
    account.update!(locale: 'en')
    expect(described_class.texto(porta.reload)).to include('Someone from the team')

    porta.update!(mensagem: 'Bem-vindo!')
    expect(described_class.texto(porta, com_agente)).to eq('Bem-vindo!')
  end
end
