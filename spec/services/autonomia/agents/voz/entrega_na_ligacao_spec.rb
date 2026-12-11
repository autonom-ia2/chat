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

  it 'sem ✓✓ antes da espera: nada; passada a espera, contexto (ela não comenta por conta própria), uma vez' do
    escrita

    expect(entrega.novidades).to be_empty

    travel described_class::ESPERA
    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(false)
    expect(novidade.texto).to include('Não comente isso por conta própria')
    expect(entrega.novidades).to be_empty
  end

  it 'chegou depois do "ainda não": contexto para avisar que já deve estar aí' do
    mensagem = escrita
    travel described_class::ESPERA
    entrega.novidades
    mensagem.update!(status: :delivered)

    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(false)
    expect(novidade.texto).to start_with('Chegou agora')
  end

  it 'visto direto depois do "ainda não" também fecha o assunto, sem dizer que ele abriu' do
    mensagem = escrita
    travel described_class::ESPERA
    entrega.novidades
    mensagem.update!(status: :read)

    expect(textos.sole).to start_with('Chegou agora').and include('Nunca diga que ele abriu')
  end

  it 'não saiu: pede fala, com o principal na ligação e o que precisa estar na mão no combinado com a equipe' do
    escrita.update!(status: :failed)

    novidade = entrega.novidades.sole

    expect(novidade.falar).to be(true)
    expect(novidade.texto).to include('fale o principal na ligação').and include('depende da equipe')
  end

  it 'o material das ferramentas pelo robô conta; a resposta do texto, a de um evento, a da equipe e as de antes, não' do
    material = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                                content: 'Voucher da viagem', status: :delivered,
                                content_attributes: { Autonomia::Agents::Tools::EntregaPublicada::CHAVE => 'token' })
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'resposta',
                     status: :delivered, content_attributes: { 'autonomia_reply_to_message_id' => desde })
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'do evento',
                     status: :failed, content_attributes: { Autonomia::Agents::Tools::Evento::CHAVE => 'pagou',
                                                            Autonomia::Agents::Tools::EntregaPublicada::CHAVE => 'outro' })
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: equipe, content: 'da equipe',
                     status: :delivered, content_attributes: { marca => call.id })
    Message.find(desde).update!(status: :delivered)

    expect(textos).to eq([format(described_class::ENTREGUE, o_que: JSON.generate(material.content))])
  end

  it 'a marca de outra ligação não conta' do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'outra',
                     status: :delivered, content_attributes: { marca => call.id + 1 })

    expect(entrega.novidades).to be_empty
  end
end
