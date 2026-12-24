require 'rails_helper'

# #4010: a caixa que vende ficou sem ninguém respondendo.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::DirectParadoJob do
  include_context 'with a venda na conversa'

  let!(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
  let!(:atendente) { na_porta(agente('Ana')) }
  let(:avisar) { Crm::MetaAds::ComentariosIa::Venda::Avisar }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow(avisar).to receive(:direct_parado)
  end

  def tirar!
    Autonomia::Agents::Operate::InboxConnector.new(agent: atendente, inbox: inbox).perform(connect: false)
  end

  it 'tirar a atendente do Direct pede a conferência, com quem fez' do
    Current.user = user

    expect { tirar! }.to have_enqueued_job(described_class).with(inbox.id, user.id).at_least(:once)
  ensure
    Current.reset
  end

  it 'parar a atendente também; sem a chave da conta, nem o job', :aggregate_failures do
    expect { atendente.update!(status: :paused) }.to have_enqueued_job(described_class).with(inbox.id, nil)

    atendente.update!(status: :active)
    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    expect { atendente.reload.update!(status: :paused) }.not_to have_enqueued_job(described_class)
  end

  it 'avisa uma vez por parada' do
    tirar!
    2.times { described_class.perform_now(inbox.id, nil) }

    expect(avisar).to have_received(:direct_parado).once
  end

  it 'já há outra respondendo, ou nada vende ali: não avisa' do
    described_class.perform_now(inbox.id, nil)
    tirar!
    care.update!(selling_since: nil)
    described_class.perform_now(inbox.id, nil)

    expect(avisar).not_to have_received(:direct_parado)
  end
end
