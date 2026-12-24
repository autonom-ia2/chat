require 'rails_helper'

# #4010: o turno do atendimento com a venda no Direct.
RSpec.describe Autonomia::Agents::Operate::Responder do
  include_context 'with a venda na conversa'

  let!(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
  let(:config) { {} }
  let!(:atendente) { na_porta(agente('Ana', instruction: 'Receba bem.', config: { 'with_knowledge' => false }.merge(config))) }
  let(:vinculo) { Autonomia::Agents::AgentInbox.kept.find_by!(agent: atendente, inbox: inbox) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil, ai_assignee: vinculo.agent_bot) } }
  let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
  let(:dados) { { quer_comprar: true, whatsapp: '11987654321', ofereci: true, produto: care.id, falado: care.id } }
  let(:motor) { instance_double(venda::Resposta, answer: resposta_da_lia('Que bom!'), dados: dados, sem_resposta?: false) }

  around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run } }

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Quero! 11 98765-4321')
    allow(venda::Resposta).to receive(:new).and_return(motor)
    lia_responde('Olá!')
  end

  def responder = described_class.new(conversation: conversation.reload, agent_inbox: vinculo).perform
  def espera? = conversation.reload.bot_handoff_waiting?

  it 'guarda o que ela disse, avisa a equipe e marca a oferta que saiu; o número não vai no job', :aggregate_failures do
    expect { responder }.to have_enqueued_job(venda::AvisarJob).with(kind_of(Integer), 'wants').once

    expect(Crm::MetaAdsCommentSale.sole).to have_attributes(phone: '+5511987654321', wants_at: be_present, offered_at: be_present)
    expect(enqueued_jobs.to_json).not_to include('11987654321')
  end

  it 'ninguém passa: ela segue com a atendente' do
    responder

    expect(espera?).to be(false)
  end

  # O modelo pode marcar a passagem no mesmo turno da compra, porque a fala diz que chamou alguém.
  context 'when o modelo marca também a passagem' do
    let(:resposta) do
      Autonomia::Agents::AnswerResult.new(reply: 'Já chamei a dona.', confidence: 0.9, handoff: { should: true, reason: 'human_requested' })
    end
    let(:motor) { instance_double(venda::Resposta, answer: resposta, dados: dados, sem_resposta?: false) }
    let(:contrato) { Autonomia::Agents::ContratoDoFunil }

    before do
      user
      allow(contrato).to receive(:avaliar_depois_da_fala)
    end

    def avisou? = Autonomia::Agents::AgentEvent.avisou_que_chama_alguem.exists?(conversation_id: conversation.id)

    [true, false].each do |so_informa|
      describe "com agente_so_informa #{so_informa ? 'ligada' : 'desligada'}" do
        before { account.public_send(so_informa ? :enable_features! : :disable_features!, Autonomia::Agents::AgenteSoInforma::FLAG) }

        # Com a flag, a passagem é só o registro do turno; sem ela, a conversa vai mesmo para a espera.
        define_method(:passou?) { so_informa ? avisou? && !espera? : espera? && !avisou? }

        it 'compra: a dona é chamada uma vez, pela venda, e a pessoa segue com a atendente', :aggregate_failures do
          expect { responder }.to have_enqueued_job(venda::AvisarJob).with(kind_of(Integer), 'wants').once

          expect(Crm::MetaAdsCommentSale.sole.wants_at).to be_present
          expect(conversation.messages.outgoing.last.content).to eq('Já chamei a dona.')
          expect([espera?, avisou?]).to eq([false, false])
          expect(contrato).not_to have_received(:avaliar_depois_da_fala)
          expect(conversation.reload.ai_assignee).to eq(vinculo.agent_bot)
        end

        it 'compra, com o aviso entregue: um só no sino da dona, e o CRM não tira a conversa', :aggregate_failures do
          responder
          venda::AvisarJob.perform_now(Crm::MetaAdsCommentSale.sole.id, 'wants')

          expect(user.notifications.where(primary_actor: conversation).pluck(:notification_type)).to eq(['venda_no_direct'])
          expect(venda::Ativa.segura?(conversation.reload)).to be(true)
        end

        it 'reclamação sem compra: passa como sempre, sem aviso de venda', :aggregate_failures do
          dados.merge!(quer_comprar: false, whatsapp: nil, ofereci: false)

          expect { responder }.not_to have_enqueued_job(venda::AvisarJob)
          expect(Crm::MetaAdsCommentSale.count).to eq(0)
          expect(passou?).to be(true)
        end

        it 'ninguém recebe o aviso da compra: ela fica guardada e a passagem vale', :aggregate_failures do
          Crm::MetaAdsSaleAlert.create!(account: account, user: user, wants: false)
          responder

          expect(Crm::MetaAdsCommentSale.sole.wants_at).to be_present
          expect(passou?).to be(true)
        end

        it 'ela já queria comprar e insiste em falar com alguém: não há aviso novo, e a passagem vale', :aggregate_failures do
          Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: 1.hour.ago)

          expect { responder }.not_to have_enqueued_job(venda::AvisarJob)
          expect(passou?).to be(true)
        end

        it 'a dona já tinha falado com ela por um preço, e agora ela quer comprar: um aviso novo, sem passagem', :aggregate_failures do
          Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, price_asked_at: 1.hour.ago,
                                          contacted_at: 5.minutes.ago)

          expect { responder }.to have_enqueued_job(venda::AvisarJob).with(kind_of(Integer), 'wants').once
          expect([espera?, avisou?]).to eq([false, false])
        end

        it 'a dona já tinha falado com ela: não há aviso novo, e a passagem vale', :aggregate_failures do
          Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: 1.hour.ago, contacted_at: 5.minutes.ago)

          expect { responder }.not_to have_enqueued_job(venda::AvisarJob)
          expect(passou?).to be(true)
        end
      end
    end
  end

  context 'when nenhuma versão da fala passou' do
    let(:dados) { { quer_comprar: false, produto: care.id, falado: care.id } }
    let(:motor) { instance_double(venda::Resposta, answer: resposta_da_lia(''), dados: dados, sem_resposta?: true) }

    it 'a dona é avisada como de um preço que a atendente não sabe' do
      expect { responder }.to have_enqueued_job(venda::AvisarJob).with(kind_of(Integer), 'price')
    end

    context 'with vários produtos e nenhum indicado' do
      let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil, ai_assignee: vinculo.agent_bot) }
      let(:dados) { { quer_comprar: false, produto: nil, falado: nil } }

      before { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Mentoria', selling_since: 1.hour.ago) }

      it 'a equipe é avisada pela mensagem dela, sem linha de venda', :aggregate_failures do
        expect { responder }.to have_enqueued_job(venda::SemRespostaJob).with(conversation.messages.incoming.last.id).once

        expect(Crm::MetaAdsCommentSale.count).to eq(0)
      end

      it 'com resposta, ninguém é avisado' do
        allow(motor).to receive_messages(answer: resposta_da_lia('De qual você fala?'), sem_resposta?: false)

        expect { responder }.not_to have_enqueued_job(venda::SemRespostaJob)
      end
    end
  end

  context 'when a IA falhou antes de responder' do
    let(:dados) { {} }
    let(:motor) { instance_double(venda::Resposta, answer: nil, dados: dados, sem_resposta?: false) }

    it 'com um produto só, a equipe é avisada pela mensagem dela', :aggregate_failures do
      expect { responder }.to have_enqueued_job(venda::SemRespostaJob).with(conversation.messages.incoming.last.id).once

      expect(espera?).to be(false)
    end

    it 'o turno que já avisou não avisa de novo' do
      allow(motor).to receive_messages(answer: resposta_da_lia(''), dados: { quer_comprar: true, produto: care.id })

      expect { responder }.not_to have_enqueued_job(venda::SemRespostaJob)
    end
  end

  context 'with a chave desligada' do
    it 'o motor e o pedido são os de sempre', :aggregate_failures do
      account.disable_features!(venda::FLAG)
      responder

      expect(venda::Resposta).not_to have_received(:new)
      expect(Autonomia::Agents::Answerer).to have_received(:new)
      expect(Crm::MetaAdsCommentSale.count).to eq(0)
    end
  end

  describe 'parou de vender' do
    before { care.update!(selling_since: nil) }

    it 'agente que já era da conta: responde como sempre e nunca passa a conversa', :aggregate_failures do
      responder

      expect(venda::Resposta).not_to have_received(:new)
      expect(espera?).to be(false)
    end

    context 'with a atendente que a venda criou' do
      let(:config) { { 'venda' => venda.impressao('Receba bem.') } }
      let(:dados) { {} }

      it 'acolhe e a equipe recebe a conversa, sem aviso da venda', :aggregate_failures do
        allow(motor).to receive(:sem_resposta?).and_return(true)
        expect { responder }.not_to have_enqueued_job(venda::AvisarJob)

        expect(enqueued_jobs.pluck(:job)).not_to include(venda::SemRespostaJob)
        expect(conversation.messages.outgoing.last.content).to eq('Que bom!')
        expect(espera?).to be(true)
      end

      it 'sem a chave de IA da conta, passa sem ir ao modelo com a da plataforma', :aggregate_failures do
        create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'chave-da-plataforma')
        account.hooks.where(app_id: 'crm_kanban_ai').destroy_all
        responder

        expect(venda::Resposta).not_to have_received(:new)
        expect(Autonomia::Agents::Answerer).not_to have_received(:new)
        expect(espera?).to be(true)
      end

      it 'com a chave desligada depois, também: ninguém fica falando sozinho' do
        account.disable_features!(venda::FLAG)
        responder

        expect(espera?).to be(true)
      end
    end
  end
end
