require 'rails_helper'

# #4188 — o que o cliente falou em áudio nas mensagens anteriores vai ao modelo, no lugar de cada uma. O modelo e a transcrição são dublês;
# nenhuma chamada paga sai daqui.
RSpec.describe Autonomia::Agents::Operate::FalaNoHistorico, :aggregate_failures do
  rotulo = Autonomia::Agents::Operate::NoMeioDoTurno::AUDIO_TRANSCRITO

  describe 'o espaço das falas' do
    let(:config) { Autonomia::Agents::Config }

    # textos: o que está escrito em cada mensagem. falas: { posição => o que foi falado nela }.
    def montar(textos, falas)
      mensagens = textos.each_index.map { |id| instance_double(Message, id: id) }
      itens = textos.map { |texto| { role: 'user', content: texto } }
      described_class.new(itens, mensagens, falas.transform_values { |fala| Array(fala) })
    end

    it 'cada fala fica no lugar dela, com o rótulo, junto do que foi escrito' do
      conversa = montar(['oi', '', 'segue a placa'], 1 => 'cobre farol?', 2 => %w[um dois])

      expect(conversa.itens.pluck(:content)).to eq(['oi', "#{rotulo}cobre farol?", "segue a placa\n#{rotulo}um\n#{rotulo}dois"])
      expect(conversa).to be_inteira(1)
      expect(conversa).not_to be_inteira(9)
    end

    it 'sem fala, os itens são os de sempre' do
      expect(montar(['oi', nil], {}).itens).to eq([{ role: 'user', content: 'oi' }, { role: 'user', content: nil }])
    end

    it 'a fala longa perde o meio, nunca o fim, e cabe no teto da mensagem' do
      conversa = montar([''], 0 => "bati o carro #{'e parei ' * 900}cobre o farol?")
      fala = conversa.itens.sole[:content]

      expect(fala).to start_with("#{rotulo}bati o carro").and end_with('cobre o farol?')
      expect(fala.length).to be_between(config::MAX_HISTORY_ITEM_CHARS - 2, config::MAX_HISTORY_ITEM_CHARS)
      expect(conversa).not_to be_inteira(0)
    end

    it 'as falas usam o espaço que sobra, a mais recente primeiro: nenhuma mensagem escrita sai' do
      textos = ['a primeira', *(['x' * 3_900] * 9), '', '', '']
      falas = { 10 => 'antiga ' * 500, 11 => 'do meio ' * 500, 12 => 'cobre farol?' }
      itens = montar(textos, falas).itens
      enviado = Autonomia::Agents::PromptParts::Historico.capar(itens)

      expect(enviado.first[:content]).to eq('a primeira')
      expect(enviado.last[:content]).to eq("#{rotulo}cobre farol?")
      expect(itens[11][:content].length).to be > itens[10][:content].to_s.length
    end

    it 'o que não chega ao modelo não está inteiro' do
      conversa = montar(['a pergunta', *(['x' * 4_000] * 10)], {})

      expect(conversa).not_to be_inteira(0)
      expect(conversa).to be_inteira(1)
    end

    it 'na conversa que já passou do teto, a fala recente continua chegando' do
      enviado = Autonomia::Agents::PromptParts::Historico.capar(montar([*(['x' * 4_000] * 12), '', 'ABC1D23'], 12 => 'cobre farol?').itens)

      expect(enviado.last(2).pluck(:content)).to eq(["#{rotulo}cobre farol?", 'ABC1D23'])
    end
  end

  {
    'no site' => -> { create(:channel_widget, account: account).inbox },
    'no WhatsApp' => lambda {
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    }
  }.each do |canal, caixa|
    describe "o turno #{canal}" do
      let(:account) { conta_da_fase2 }
      let(:inbox) { instance_exec(&caixa) }
      let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
      let(:agent_inbox) do
        Autonomia::Agents::AgentInbox.create!(agent: criar_principal(account), inbox: inbox, account: account,
                                              agent_bot: create(:agent_bot, account: account))
      end
      let(:transcricoes) { instance_double(Crm::Ai::TranscriptionClient, transcribe: 'texto pago') }
      let(:pedidos) { [] }

      around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'true') { example.run } }

      before do
        allow(Crm::Ai::CredentialResolver).to receive(:new)
          .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
        allow(Crm::Ai::TranscriptionClient).to receive(:new).and_return(transcricoes)
        allow(Autonomia::Agents::Answerer).to receive(:new) do |**pedido|
          pedidos << pedido
          instance_double(Autonomia::Agents::Answerer, answer: nil)
        end
      end

      def do_agente(texto) = mensagem(texto, tipo: :outgoing, sender: agent_inbox.agent_bot)

      def mensagem(texto, tipo: :incoming, **extras)
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: tipo, content: texto,
                         created_at: 1.hour.ago + conversation.messages.count.minutes, **extras)
      end

      def audio(falado, texto: nil, **extras)
        mensagem(texto, **extras).tap do |enviada|
          enviada.attachments.create!(account: account, file_type: :audio, external_url: 'https://exemplo.invalid/audio.ogg')
                 .update!(meta: { 'transcribed_text' => falado }.compact)
        end
      end

      def pedido
        ultima = conversation.messages.incoming.reorder(:created_at).last
        Autonomia::Agents::Operate::Responder.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: ultima.id).send(:answer)
        pedidos.last
      end

      def historico = pedido[:history].pluck(:content).compact_blank

      it 'a pergunta em áudio continua na conversa depois que ele manda a placa, sem transcrever de novo' do
        audio('oi, cobre farol?')
        do_agente('Qual é a placa?')
        mensagem('ABC1D23')

        expect(historico).to eq(["#{rotulo}oi, cobre farol?", 'Qual é a placa?', 'ABC1D23'])
        expect(pedidos.last[:query]).to include('ABC1D23')
        expect(transcricoes).not_to have_received(:transcribe)
      end

      it 'o áudio que o turno responde vai só na pergunta' do
        do_agente('Oi! Como posso ajudar?')
        audio('cobre farol?')

        expect(historico).to eq(['Oi! Como posso ajudar?'])
        expect(pedidos.last[:query]).to eq("#{rotulo}cobre farol?")
      end

      it 'o áudio que ninguém transcreveu, o que ele apagou, o da equipe e a gravação da ligação ficam de fora' do
        audio(nil)
        audio('os dois lados da ligação', texto: 'WhatsApp Call', content_type: :voice_call)
        audio('apaguei isto', content_attributes: { 'deleted_by_contact_at' => Time.current.iso8601 })
        audio('voz da equipe', tipo: :outgoing)
        mensagem('ABC1D23')

        expect(historico.join).to include('ABC1D23')
        expect(historico.join).not_to include(rotulo)
        expect(transcricoes).not_to have_received(:transcribe)
      end
    end
  end
end
