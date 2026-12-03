require 'rails_helper'
require_relative '../inbound_context'

# #3327: a lista e os botões que outra empresa manda chegam com as opções (chave `waha_options` do conector).
describe Waha::RichNative::Inbound::Options do
  include_context 'with a waha inbox and its connector'

  let(:texto) { "Como podemos ajudar?\nToque para selecionar um item." }
  let(:lista) do
    { kind: 'list', button: 'Ver assuntos',
      sections: [{ title: 'Compra', options: [{ id: 'op_1', title: 'Acompanhar pedido', description: 'Onde está a entrega' },
                                              { id: 'op_2', title: 'Trocar', description: nil }] },
                 { title: nil, options: [{ id: 'op_3', title: 'Falar com uma pessoa' }] }] }
  end
  let(:botoes) { { kind: 'buttons', sections: [{ options: [{ id: 'sim', title: 'Sim' }, { id: 'nao', title: 'Não' }] }] } }

  def recebida(options, **extra)
    from_connector({ waha_options: options }, content: texto, **extra)
  end

  def gravadas(message)
    message.content_attributes['received_options']
  end

  describe 'with the flag' do
    before { flag_on! }

    it 'keeps the button, the sections and the descriptions of a received list' do
      message = recebida(lista)

      expect(gravadas(message)).to eq(
        'kind' => 'list', 'button' => 'Ver assuntos',
        'sections' => [{ 'title' => 'Compra',
                         'options' => [{ 'id' => 'op_1', 'title' => 'Acompanhar pedido', 'description' => 'Onde está a entrega' },
                                       { 'id' => 'op_2', 'title' => 'Trocar' }] },
                       { 'options' => [{ 'id' => 'op_3', 'title' => 'Falar com uma pessoa' }] }]
      )
      expect(message.content_attributes).not_to have_key('waha_options')
      expect(message).to be_incoming
    end

    it 'keeps the received buttons' do
      expect(gravadas(recebida(botoes))).to eq(
        'kind' => 'buttons', 'sections' => [{ 'options' => [{ 'id' => 'sim', 'title' => 'Sim' }, { 'id' => 'nao', 'title' => 'Não' }] }]
      )
    end

    it 'leaves the message without the key exactly as it was' do
      message = from_connector({}, content: texto)

      expect(message.content).to eq(texto)
      expect(message.content_attributes).not_to have_key('received_options')
    end

    it 'keeps the other connector keys working in the same message' do
      message = from_connector({ waha_options: botoes, waha_context: { forwarded: true, forwarding_score: 1 } }, content: texto)

      expect(message.content_attributes).to include('received_options', 'forwarded' => true)
    end

    it 'stores nothing, and never the raw key, when the data is not a list or buttons' do
      [nil, 'texto', [], {}, { kind: 'outro', sections: botoes[:sections] }, { kind: 'list' }, { kind: 'list', sections: 'x' },
       { kind: 'list', sections: [{ title: 'Vazia', options: [] }, 'x', { options: [{ id: 'sem titulo' }, { title: ' ' }, { title: 5 }] }] }]
        .each do |invalid|
        message = recebida(invalid)

        expect(message.content).to eq(texto)
        expect(message.content_attributes.keys & %w[waha_options received_options]).to eq([])
      end
    end

    it 'limits the size of each text and the number of options' do
      longa = { id: 'i' * 2000, title: 'o' * 2000, description: 'd' * 2000 }
      secoes = Array.new(3) { { title: 't' * 2000, options: Array.new(60) { longa } } }
      received = gravadas(recebida({ kind: 'list', button: 'b' * 2000, sections: secoes }))
      option = received['sections'].first['options'].first

      expect(received['button'].size).to eq(described_class::BUTTON_LIMIT)
      expect(received['sections'].sum { |section| section['options'].size }).to eq(described_class::MAX_OPTIONS)
      expect(received['sections'].first['title'].size).to eq(described_class::TITLE_LIMIT)
      expect(option.transform_values(&:size)).to eq('id' => described_class::ID_LIMIT, 'title' => described_class::TITLE_LIMIT,
                                                    'description' => described_class::DESCRIPTION_LIMIT)
    end

    it 'ignores the key in a message we sent and in a private note' do
      [{ message_type: :outgoing }, { message_type: :outgoing, private: true }].each do |nossa|
        expect(recebida(lista, **nossa).content_attributes.keys & %w[waha_options received_options]).to eq([])
      end
    end

    it 'drops the key when the sender is not the connector' do
      message = recebida(lista, user: agent)

      expect(message.content).to eq(texto)
      expect(message.content_attributes.keys & %w[waha_options received_options]).to eq([])
    end
  end

  it 'without the flag drops the key and keeps the message as it is today' do
    message = recebida(lista)

    expect(message.content).to eq(texto)
    expect(message.content_attributes.keys & %w[waha_options received_options]).to eq([])
  end

  it 'does not let the public API forge the stored options' do
    forged = { 'received_options' => { 'kind' => 'list', 'sections' => [] }, 'in_reply_to' => 1 }

    expect(Waha::RichNative::ForgeryGuard.clean(forged, inbox: inbox, incoming: true)).to eq('in_reply_to' => 1)
  end
end
