require 'rails_helper'

# #3642 M2 — o que a agente mandou por escrito durante a ligação chegou ao WhatsApp do cliente? A voz fica sabendo pelo
# status da mensagem (o ✓✓ que o conector da caixa devolve): o que só informa vira contexto, e o que não chegou dá ao
# cliente outro caminho (falar o principal na ligação). Cada aviso uma vez, e só para a frente.
RSpec.describe Autonomia::Agents::Voz::EntregaNaLigacao do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:robo) { create(:agent_bot, account: account) }
  let(:equipe) { create(:user, account: account) }
  let!(:desde) do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                     content: 'antes da ligação').id
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'in_progress', meta: { Waha::Ligacoes::Ia::Ligacao::DESDE => desde })
  end
  let(:entrega) { described_class.new(call) }
  let(:marca) { Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO }

  before { freeze_time }

  def escrita(content = 'Resumo: plano Mundo 60, R$ 210', **extras)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                     content: content, content_attributes: { marca => call.id }, **extras)
  end

  def textos = entrega.novidades.map(&:texto)

  it 'entregue: contexto, sem fala, com o começo do que ela mandou' do
    mensagem = escrita
    mensagem.update!(status: :delivered)

    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(false)
    expect(novidade.texto).to eq(format(described_class::ENTREGUE, o_que: '"Resumo: plano Mundo 60, R$ 210"'))
    expect(entrega.novidades).to be_empty
  end

  it 'lido depois de entregue: um aviso a mais, que proíbe comentar que ele abriu' do
    mensagem = escrita
    mensagem.update!(status: :delivered)
    entrega.novidades
    mensagem.update!(status: :read)

    expect(textos.sole).to start_with('O cliente já abriu').and include('nunca comente que ele abriu')
  end

  it 'lido antes de a ponte ver o entregue: o entregue que vier depois não volta atrás' do
    escrita.update!(status: :read)

    expect(textos.size).to eq(1)
    expect(entrega.novidades).to be_empty
  end

  it 'sem ✓✓ antes da espera: nada; passada a espera, pede fala com outro caminho, uma vez' do
    escrita

    expect(entrega.novidades).to be_empty

    travel described_class::ESPERA
    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(true)
    expect(novidade.texto).to include('ofereça falar agora o principal')
    expect(entrega.novidades).to be_empty
  end

  it 'chegou depois do "pode demorar": contexto para avisar que já deve estar aí' do
    mensagem = escrita
    travel described_class::ESPERA
    entrega.novidades
    mensagem.update!(status: :delivered)

    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(false)
    expect(novidade.texto).to start_with('Agora chegou')
  end

  it 'não saiu: pede fala para dizer que não conseguiu e falar o principal' do
    escrita.update!(status: :failed)

    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(true)
    expect(novidade.texto).to include('não conseguiu mandar agora e fale o principal')
  end

  it 'o material das ferramentas pelo robô conta; a resposta do texto, a da equipe e as de antes da ligação, não' do
    material = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                                content: 'Voucher da viagem', status: :delivered)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'resposta',
                     status: :delivered, content_attributes: { 'autonomia_reply_to_message_id' => desde })
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: equipe, content: 'da equipe',
                     status: :delivered)
    Message.find(desde).update!(status: :delivered)

    expect(textos).to eq([format(described_class::ENTREGUE, o_que: JSON.generate(material.content))])
  end

  it 'a marca de outra ligação não conta' do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: equipe, content: 'outra',
                     status: :delivered, content_attributes: { marca => call.id + 1 })

    expect(entrega.novidades).to be_empty
  end
end
