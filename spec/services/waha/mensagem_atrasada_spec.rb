require 'rails_helper'
require Rails.root.join('spec/services/waha/rich_native/inbound_context').to_s

# #4265: a mensagem que o conector entregou atrasada (painel fora). Se a equipe já respondeu depois da hora em que o
# cliente escreveu, pelo painel ou pelo celular, o robô não responde àquela mensagem.
RSpec.describe Waha::MensagemAtrasada do
  include_context 'with a waha inbox and its connector'

  let(:robo) { create(:agent_bot, account: account, outgoing_url: 'https://robo.example/hook') }
  let(:escreveu) { 10.minutes.ago }

  def do_cliente(quando = escreveu, **) = from_connector({ 'waha_sent_at' => quando.to_i }, **)

  def pelo_celular(quando, extras = {})
    from_connector({ 'waha_sent_at' => quando.to_i, 'external_echo' => true }.merge(extras), message_type: :outgoing)
  end

  def pelo_painel(quando, **atributos)
    create(:message, { conversation: conversation, inbox: inbox, account: account, message_type: :outgoing, sender: agent,
                       content: 'Respondi', created_at: quando }.merge(atributos))
  end

  def aviso_de(mensagem) = Events::Base.new('message.created', Time.zone.now, message: mensagem)

  describe '.respondida?' do
    it 'a equipe respondeu pelo painel depois que o cliente escreveu' do
      pelo_painel(5.minutes.ago)

      expect(described_class.respondida?(do_cliente)).to be(true)
    end

    it 'a resposta pelo celular vale, chegando antes ou depois dela' do
      mensagem = do_cliente
      expect(described_class.respondida?(mensagem)).to be(false)

      pelo_celular(5.minutes.ago)

      expect(described_class.respondida?(mensagem)).to be(true)
    end

    it 'a resposta pelo celular a uma pergunta anterior não cala a seguinte' do
      pelo_celular(12.minutes.ago)

      expect(described_class.respondida?(do_cliente)).to be(false)
    end

    it 'vale a resposta dada em outra conversa do mesmo cliente' do
      pelo_painel(5.minutes.ago)
      nova = create(:conversation, inbox: inbox, account: account, contact: conversation.contact, contact_inbox: conversation.contact_inbox)

      expect(described_class.respondida?(do_cliente(target_conversation: nova))).to be(true)
    end

    it 'nota interna, robô, automação, campanha, envio que falhou e robô de fora não contam' do
      pelo_painel(5.minutes.ago, private: true)
      pelo_painel(5.minutes.ago, sender: robo)
      pelo_painel(5.minutes.ago, content_attributes: { 'automation_rule_id' => 1 })
      pelo_painel(5.minutes.ago, additional_attributes: { 'campaign_id' => 1 })
      pelo_painel(5.minutes.ago, status: :failed)
      pelo_celular(5.minutes.ago, 'waha_from_api' => true)

      expect(described_class.respondida?(do_cliente)).to be(false)
    end

    it 'a resposta de antes da pergunta não conta' do
      pelo_painel(11.minutes.ago)

      expect(described_class.respondida?(do_cliente)).to be(false)
    end

    it 'sem a hora do motor, nada muda' do
      pelo_painel(5.minutes.ago)

      expect(described_class.respondida?(from_connector({}))).to be(false)
    end
  end

  describe 'a hora só vale vinda do conector' do
    it 'mandada por outra pessoa, sai' do
      mensagem = from_connector({ 'waha_sent_at' => escreveu.to_i, 'waha_from_api' => true }, user: agent)

      expect(mensagem.content_attributes.keys).not_to include('waha_sent_at', 'waha_from_api')
    end

    it 'com valor que não é hora, sai' do
      expect(from_connector({ 'waha_sent_at' => 'ontem' }).content_attributes).not_to have_key('waha_sent_at')
    end
  end

  describe 'a nossa IA' do
    it 'cala a respondida e responde a próxima do cliente' do
      pelo_painel(5.minutes.ago)
      respondida = do_cliente
      proxima = do_cliente(Time.current)
      da_equipe = Autonomia::Agents::Operate::PessoaDaEquipe

      expect(da_equipe.respondeu_depois?(conversation, respondida.id)).to be(true)
      expect(da_equipe.respondeu_depois?(conversation, proxima.id)).to be(false)
    end

    it 'o eco de uma resposta antiga, que chegou depois da pergunta, não a cala' do
      allow(Autonomia::Agents::Fase2).to receive(:ligada?).and_return(true)
      mensagem = do_cliente
      pelo_celular(12.minutes.ago)

      expect(Autonomia::Agents::Operate::PessoaDaEquipe.respondeu_depois?(conversation, mensagem.id)).to be(false)
    end

    it 'espera um pouco antes de responder a atrasada, e a da hora como sempre' do
      agente = instance_double(Autonomia::Agents::Agent)
      vinculo = instance_double(Autonomia::Agents::AgentInbox, agent: agente)
      job = Autonomia::Agents::Operate::ReplyJob
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(vinculo)
      allow(Autonomia::Agents::Operate::EsperaDaFala).to receive(:da_rajada).and_return(3.seconds)
      allow_any_instance_of(job).to receive(:abrir_turno) # rubocop:disable RSpec/AnyInstance
      atrasada = do_cliente
      na_hora = do_cliente(Time.current)

      freeze_time do
        expect { job.perform_now(conversation.id, atrasada.id) }.to have_enqueued_job(job).at(20.seconds.from_now)
        expect { job.perform_now(conversation.id, na_hora.id) }.to have_enqueued_job(job).at(3.seconds.from_now)
      end
    end
  end

  describe 'o robô de fora' do
    before { create(:agent_bot_inbox, inbox: inbox, agent_bot: robo) }

    it 'não é chamado para a que a equipe já respondeu' do
      pelo_painel(5.minutes.ago)
      mensagem = do_cliente

      expect { Waha::MensagemAtrasadaJob.perform_now(mensagem) }.not_to have_enqueued_job(AgentBots::WebhookJob)
    end

    it 'recebe a atrasada um pouco depois, se ninguém respondeu' do
      mensagem = do_cliente

      expect { AgentBotListener.instance.message_created(aviso_de(mensagem)) }
        .to have_enqueued_job(Waha::MensagemAtrasadaJob).with(mensagem)
      expect { Waha::MensagemAtrasadaJob.perform_now(mensagem) }.to have_enqueued_job(AgentBots::WebhookJob)
    end

    it 'não recebe a atrasada, se a resposta pelo celular chegou logo atrás' do
      mensagem = do_cliente
      pelo_celular(5.minutes.ago)

      expect { Waha::MensagemAtrasadaJob.perform_now(mensagem) }.not_to have_enqueued_job(AgentBots::WebhookJob)
    end

    it 'recebe na hora a que chegou na hora, mesmo com uma resposta logo depois de escrita' do
      mensagem = do_cliente(5.seconds.ago)
      pelo_painel(2.seconds.ago)

      expect { AgentBotListener.instance.message_created(aviso_de(mensagem)) }.to have_enqueued_job(AgentBots::WebhookJob)
    end

    describe 'a ordem das mensagens do cliente' do
      def chega(mensagem) = AgentBotListener.instance.message_created(aviso_de(mensagem))
      def chegou_a_vez(mensagem) = Waha::MensagemAtrasadaJob.perform_now(mensagem)

      # Os textos que o robô de fora recebeu, na ordem.
      def ao_robo
        enqueued_jobs.select { |job| job[:job] == AgentBots::WebhookJob }
                     .map { |job| ActiveJob::Arguments.deserialize(job[:args])[1].with_indifferent_access[:content] }
      end

      it 'a seguinte espera a atrasada e vai logo depois dela' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        expect(ao_robo).to be_empty

        chegou_a_vez(atrasada)
        expect(ao_robo).to eq(%w[primeira segunda])

        chegou_a_vez(seguinte)
        expect(ao_robo).to eq(%w[primeira segunda])
      end

      it 'a atrasada que a equipe já respondeu não vai, e a seguinte vai' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        pelo_celular(5.minutes.ago)

        chegou_a_vez(atrasada)

        expect(ao_robo).to eq(%w[segunda])
      end

      it 'duas atrasadas: a segunda ainda espera a vez dela, e a que vem depois também' do
        primeira = do_cliente(content: 'primeira')
        chega(primeira)
        travel 10.seconds
        segunda = do_cliente(content: 'segunda')
        terceira = do_cliente(Time.current, content: 'terceira')
        chega(segunda)
        chega(terceira)
        travel 11.seconds

        chegou_a_vez(primeira)
        expect(ao_robo).to eq(%w[primeira])

        travel 10.seconds
        chegou_a_vez(segunda)
        expect(ao_robo).to eq(%w[primeira segunda terceira])
      end

      it 'a atrasada apagada enquanto esperava não prende a seguinte' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        atrasada.destroy!

        chegou_a_vez(seguinte)

        expect(ao_robo).to eq(%w[segunda])
      end

      it 'falhou no meio: ela continua na frente e vai na nova tentativa, uma vez só' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        allow(described_class).to receive(:respondida?).and_raise(ActiveRecord::ConnectionNotEstablished)

        expect { chegou_a_vez(atrasada) }.to have_enqueued_job(Waha::MensagemAtrasadaJob).with(atrasada)
        expect(ao_robo).to be_empty

        allow(described_class).to receive(:respondida?).and_call_original
        chegou_a_vez(seguinte)
        chegou_a_vez(atrasada)
        expect(ao_robo).to eq(%w[primeira segunda])
      end

      it 'falhou em todas as tentativas: sai da fila e não prende a seguinte' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        allow(described_class).to receive(:respondida?).and_call_original
        allow(described_class).to receive(:respondida?).with(atrasada).and_raise(ActiveRecord::StatementInvalid)
        tentativa = Waha::MensagemAtrasadaJob.new(atrasada)

        expect { 6.times { tentativa.perform_now } }.to have_enqueued_job(Waha::MensagemAtrasadaJob).with(seguinte).once
        chegou_a_vez(seguinte)

        expect(ao_robo).to eq(%w[segunda])
      end

      it 'a seguinte que esgotou as tentativas por causa da primeira: as duas ficam, e a primeira ganha um job novo' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)
        allow(described_class).to receive(:respondida?).and_raise(ActiveRecord::StatementInvalid)
        tentativa = Waha::MensagemAtrasadaJob.new(seguinte)
        travel 21.seconds
        5.times { tentativa.perform_now }

        expect { tentativa.perform_now }.to have_enqueued_job(Waha::MensagemAtrasadaJob).with(atrasada).once

        allow(described_class).to receive(:respondida?).and_call_original
        chegou_a_vez(atrasada)
        expect(ao_robo).to eq(%w[primeira segunda])
      end

      it 'a primeira foi entregue por outro job antes da desistência: a seguinte ganha um job novo' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        chega(seguinte)

        expect { 2.times { Waha::FilaDoRoboDeFora.desistir(atrasada, tirar_da_fila: true) } }
          .to have_enqueued_job(Waha::MensagemAtrasadaJob).with(seguinte).twice
        chegou_a_vez(seguinte)

        expect(ao_robo).to eq(%w[segunda])
      end

      it 'com outro job soltando a mesma conversa, espera e tenta de novo' do
        atrasada = do_cliente(content: 'primeira')
        chega(atrasada)
        trava = Waha::FilaDoRoboDeFora.trava(atrasada)

        Redis::LockManager.new.with_lock(trava, 30.seconds) do
          expect { chegou_a_vez(atrasada) }.to have_enqueued_job(Waha::MensagemAtrasadaJob).with(atrasada)
          expect(ao_robo).to be_empty
        end
        chegou_a_vez(atrasada)

        expect(ao_robo).to eq(%w[primeira])
      end

      it 'a que chega enquanto a da frente está sendo entregue vai depois dela' do
        atrasada = do_cliente(content: 'primeira')
        seguinte = do_cliente(Time.current, content: 'segunda')
        chega(atrasada)
        entregues = []

        Waha::FilaDoRoboDeFora.soltar(atrasada) do |da_vez|
          chega(seguinte) if da_vez == atrasada
          entregues << da_vez
        end

        expect(entregues).to eq([atrasada, seguinte])
        expect(ao_robo).to be_empty
      end

      it 'o job agendado pela versão anterior, sem fila, avisa o robô' do
        chegou_a_vez(do_cliente(content: 'primeira'))

        expect(ao_robo).to eq(%w[primeira])
      end

      it 'depois que a atrasada saiu, a próxima vai na hora' do
        atrasada = do_cliente(content: 'primeira')
        chega(atrasada)
        chegou_a_vez(atrasada)

        chega(do_cliente(Time.current, content: 'segunda'))

        expect(ao_robo).to eq(%w[primeira segunda])
      end

      it 'a de outra conversa não espera' do
        outra = create(:conversation, inbox: inbox, account: account)
        chega(do_cliente(content: 'primeira'))

        chega(do_cliente(Time.current, content: 'de outra pessoa', target_conversation: outra))

        expect(ao_robo).to eq(['de outra pessoa'])
      end
    end
  end
end
