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
                       { 'options' => [{ 'id' => 'op_3', 'title' => 'Falar com uma pessoa' }] }],
        'text' => texto
      )
      expect(message.content_attributes).not_to have_key('waha_options')
      expect(message).to be_incoming
    end

    it 'keeps the received buttons' do
      expect(gravadas(recebida(botoes))).to eq(
        'kind' => 'buttons', 'text' => texto,
        'sections' => [{ 'options' => [{ 'id' => 'sim', 'title' => 'Sim' }, { 'id' => 'nao', 'title' => 'Não' }] }]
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

    it 'drops whole what is too big, never half of a text, and keeps the first options' do
      grande = ('x' * 2000)
      opcoes = Array.new(60) { |n| { id: grande, title: "Opção #{n}", description: grande } } + [{ id: 'y', title: grande }]
      received = gravadas(recebida({ kind: 'list', button: grande, sections: Array.new(3) { { title: grande, options: opcoes } } }))

      expect(received).not_to have_key('button')
      expect(received['sections'].map { |section| section.except('options') }).to eq([{}, {}])
      expect(received['sections'].sum { |section| section['options'].size }).to eq(described_class::MAX_OPTIONS)
      expect(received['sections'].first['options'].first).to eq('title' => 'Opção 0')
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

    describe 'the options in the message text' do
      it 'adds only titles and descriptions after the original text, never the ids' do
        message = recebida(lista)

        expect(message.content).to eq(<<~TEXTO.strip)
          #{texto}

          Opções:
          Compra
          - Acompanhar pedido: Onde está a entrega
          - Trocar
          - Falar com uma pessoa
        TEXTO
        expect(message.content).not_to include('op_1', 'op_2', 'op_3')
      end

      it 'stands alone when the message has no text' do
        message = from_connector({ waha_options: botoes }, content: nil)

        expect(message.content).to eq("Opções:\n- Sim\n- Não")
        expect(gravadas(message)['text']).to eq('')
      end

      it 'gives the events, the webhooks and the search the same text' do
        message = recebida(lista)
        found = SearchService.new(current_user: connector, current_account: account, params: { q: 'Acompanhar pedido' },
                                  search_type: 'Message').perform[:messages]

        expect(message.processed_message_content).to eq(message.content)
        expect(message.push_event_data[:content]).to eq(message.content)
        expect(message.webhook_data[:content]).to include('- Acompanhar pedido: Onde está a entrega')
        expect(found).to contain_exactly(message)
      end

      it 'gives each option to the AIs only once' do
        message = recebida(lista)
        responder = Autonomia::Agents::Operate::Responder.allocate
        responder.instance_variable_set(:@conversation, conversation)
        responder.instance_variable_set(:@agent, criar_principal(account))
        allow(responder).to receive_messages(recent_messages: [message], last_incoming_message: message,
                                             equipe: instance_double(Autonomia::Agents::Operate::HistoricoDaEquipe, aplica?: false),
                                             media: Autonomia::Agents::Operate::MessageMedia::EMPTY)
        lidos = [responder.send(:history).sole[:content], responder.send(:query),
                 Autonomia::Agents::Operate::ResumoDaMensagemRica.texto(message),
                 Crm::Ai::ContextBuilder.new(card: instance_double(Crm::Card, account: account)).send(:message_content, message)]

        lidos.each { |lido| expect(lido.scan('Acompanhar pedido').size).to eq(1) }
      end

      it 'cuts whole options from a huge list and says how many are missing' do
        opcoes = Array.new(90) { |n| { title: "Opção #{n} #{'a' * 200}" } }
        message = recebida({ kind: 'list', sections: [{ options: opcoes }] })
        linhas = message.content.lines(chomp: true)
        escritas = linhas.select { |linha| linha.start_with?('- ') }

        expect(message.content.size).to be <= texto.size + described_class::CONTENT_LIMIT + 50
        expect(escritas).to eq(opcoes.first(escritas.size).map { |opcao| "- #{opcao[:title]}" })
        expect(linhas.last).to eq("… +#{90 - escritas.size}")
        expect(gravadas(message)['sections'].first['options'].size).to eq(90)
      end

      it 'does not add the options again when the message is saved again' do
        message = recebida(lista)
        antes = message.content
        message.update!(status: :read)

        expect(message.reload.content).to eq(antes)
      end

      it 'adds the options once to each message when the connector sends the same event again' do
        textos = Array.new(2) { recebida(lista).content }

        expect(textos.uniq.size).to eq(1)
        expect(textos.first.scan('Opções:').size).to eq(1)
      end

      it 'quotes only the original text from another conversation, and the new text once it was edited' do
        citada = recebida(lista)
        outra = create(:conversation, inbox: inbox, account: account, contact: conversation.contact)
        citacao = lambda do
          from_connector({ waha_quote: { chatwoot_message_id: citada.id } }, target_conversation: outra).content_attributes['quoted_message']
        end

        expect(citacao.call['content']).to eq(texto)

        autor = Waha::RichNative::Edits.contact_author(conversation.contact_id)
        # O mesmo texto de novo não é edição: as opções continuam no `content`.
        expect(Waha::RichNative::Edits.apply!(citada, content: texto, author: autor)).to be(false)
        Waha::RichNative::Edits.apply!(citada, content: 'Texto novo', author: autor)
        expect(citacao.call['content']).to eq('Texto novo')
      end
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
