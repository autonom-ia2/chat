require 'rails_helper'

# #4010: pede o WhatsApp uma vez, antes de o prazo do Direct acabar.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::RetomarJob do
  include_context 'with a venda na conversa'

  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 3.days.ago) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil) } }
  let(:turno) { Crm::MetaAds::ComentariosIa::Venda::PedirONumero }
  let(:status) { Autonomia::Agents::Operate::Responder::Result.new(status: :replied) }

  before do
    na_porta(agente('Ana'))
    allow(turno).to receive(:new).and_return(instance_double(turno, perform: status))
  end

  def escreveu!(tempo)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Quero', created_at: tempo.ago)
    conversation.update!(last_activity_at: tempo.ago)
  end

  def venda!(tempo = 22.5.hours, **campos)
    escreveu!(tempo)
    Crm::MetaAdsCommentSale.create!({ account: account, care: care, conversation: conversation, wants_at: tempo.ago }.merge(campos))
  end

  def varreu? = described_class.perform_now.then { enqueued_jobs.any? { |job| job[:job] == described_class && job[:args].any? } }

  { 21.hours => false, 22.5.hours => true, 23.75.hours => false }.each do |ha, sai|
    it "#{ha.in_hours} h depois da última mensagem: #{sai ? 'entra' : 'não entra'}" do
      venda!(ha)

      expect(varreu?).to be(sai)
    end
  end

  it 'com número, com "não", com alguém da equipe, sem atendente ou com a chave desligada: não', :aggregate_failures do
    sale = venda!
    cabe = -> { Crm::MetaAds::ComentariosIa::Venda::Retomada.new(Crm::MetaAdsCommentSale.find(sale.id)).cabe? }
    expect(cabe.call).to be(true)

    sale.update!(phone: '+5511987654321')
    expect(cabe.call).to be(false)
    sale.update!(phone: nil, declined_at: Time.current)
    expect(cabe.call).to be(false)
    sale.update!(declined_at: nil)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: user, content: 'Oi!')
    expect(cabe.call).to be(false)
    conversation.messages.outgoing.destroy_all
    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    expect(varreu?).to be(false)
  end

  it 'quem a equipe bloqueou não recebe' do
    venda!
    conversation.contact.update!(blocked: true)

    expect(varreu?).to be(false)
  end

  it 'duas varreduras juntas: uma mensagem' do
    sale = venda!
    2.times { described_class.perform_now(sale.id) }

    expect(turno).to have_received(:new).once
  end

  context 'when a IA falha antes do envio' do
    let(:status) { Autonomia::Agents::Operate::Responder::Result.new(status: :silenced, error: 'ia_falhou') }

    it 'devolve a vez' do
      sale = venda!
      described_class.perform_now(sale.id)

      expect(sale.reload.asked_phone_again_at).to be_nil
    end
  end

  context 'when a atendente decide calar' do
    let(:status) { Autonomia::Agents::Operate::Responder::Result.new(status: :silenced, error: 'sinal') }

    it 'gasta a vez' do
      sale = venda!
      described_class.perform_now(sale.id)

      expect(sale.reload.asked_phone_again_at).to be_present
    end
  end
end
