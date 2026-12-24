require 'rails_helper'

# #4010: o modelo com que o número oficial avisa a equipe. O Garantir é dublado: nada vai à Meta.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::ModeloDoWhatsappJob do
  include_context 'with a venda na conversa'

  let!(:oficial) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end

  before { allow(Whatsapp::Templates::Garantir).to receive(:call).and_return({ status: :em_analise }) }

  it 'só pede com alguém para avisar e com a venda ligada', :aggregate_failures do
    described_class.perform_now(account.id)
    expect(Whatsapp::Templates::Garantir).not_to have_received(:call)

    Crm::MetaAdsSaleAlert.create!(account: account, user: user, phone: '+5511987654321')
    described_class.perform_now(account.id)
    expect(Whatsapp::Templates::Garantir).to have_received(:call).once.with(inbox: oficial, finalidade: :aviso_do_direct)

    account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG)
    described_class.perform_now(account.id)
    expect(Whatsapp::Templates::Garantir).to have_received(:call).once
  end

  it 'com a caixa dita, pede para ela, e não para a primeira', :aggregate_failures do
    Crm::MetaAdsSaleAlert.create!(account: account, user: user, phone: '+5511987654321')
    segunda = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox

    described_class.perform_now(account.id, segunda.id)
    expect(Whatsapp::Templates::Garantir).to have_received(:call).once.with(inbox: segunda, finalidade: :aviso_do_direct)
  end

  it 'com a Meta fora do ar, tenta de novo depois' do
    Crm::MetaAdsSaleAlert.create!(account: account, user: user, phone: '+5511987654321')
    allow(Whatsapp::Templates::Garantir).to receive(:call).and_return({ status: :indisponivel, motivo: 'meta_fora' })

    expect { described_class.perform_now(account.id) }.to have_enqueued_job(described_class).with(account.id)
  end
end
