require 'rails_helper'

# #3637, item 2: a ligação perdida e o resumo pronto reavaliam o card em foco da conversa, pelo mesmo agendador da
# mensagem nova (Crm::Ai::Observer).
RSpec.describe Crm::ReavaliarPelaLigacaoJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:vendas) { create_crm_pipeline(account: account, user: admin, name: 'Vendas') }

  before do
    allow(Crm::Config).to receive(:enabled?).and_return(true)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    clear_enqueued_jobs
  end

  def card_em_foco
    pipeline, stage = vendas
    card = account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: contact, primary_conversation: conversation,
                                     inbox: inbox, title: 'Seguro auto')
    Crm::CardConversation.find_or_create_by!(account: account, card: card, conversation: conversation)
                         .update!(is_primary: true, focused_at: 1.minute.ago)
    card
  end

  def avaliacoes_agendadas
    enqueued_jobs.select { |job| job['job_class'] == Crm::Ai::EvaluateCardJob.name }.map { |job| job['arguments'].first }
  end

  it 'agenda a avaliação do card em foco da conversa' do
    card = card_em_foco

    described_class.perform_now(conversation.id)

    expect(avaliacoes_agendadas).to eq([card.id])
  end

  it 'a conversa sem card não agenda nada' do
    described_class.perform_now(conversation.id)

    expect(avaliacoes_agendadas).to be_empty
  end

  it 'não agenda com o CRM desligado na caixa nem com a IA do CRM desligada', :aggregate_failures do
    card_em_foco
    account.crm_inbox_settings.create!(inbox: inbox, crm_enabled: false)
    described_class.perform_now(conversation.id)
    expect(avaliacoes_agendadas).to be_empty

    account.crm_inbox_settings.find_by(inbox: inbox).update!(crm_enabled: true)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(false)
    described_class.perform_now(conversation.id)
    expect(avaliacoes_agendadas).to be_empty
  end

  describe 'pelo listener do CRM' do
    let(:listener) { Crm::ConversationObserverListener.instance }
    let(:call) { create(:call, conversation: conversation) }

    def evento(nome) = Events::Base.new(nome, Time.zone.now, call: call)

    it 'a perdida e o resumo pronto enfileiram a reavaliação; a recebida não', :aggregate_failures do
      expect { listener.ligacao_perdida(evento(Events::Types::LIGACAO_PERDIDA)) }
        .to have_enqueued_job(described_class).with(conversation.id)
      expect { listener.ligacao_encerrada_com_resumo(evento(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO)) }
        .to have_enqueued_job(described_class).with(conversation.id)
      expect(listener).not_to respond_to(:ligacao_recebida)
    end
  end
end
