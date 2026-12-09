require 'rails_helper'
require Rails.root.join('lib/demo_crons')

# Kit de demo (#3557): o filtro dos crons roda também em produção, e lá não pode mudar nada.
RSpec.describe DemoCrons do
  let(:agenda) do
    { 'waha_engine_capabilities_refresh_job' => { 'cron' => '*/5 * * * *' },
      'waha_ligacoes_fim_do_toque_job' => { 'cron' => '*/1 * * * *' },
      'fetch_imap_email_inboxes_job' => { 'cron' => '*/1 * * * *' } }
  end
  let(:development) { ActiveSupport::StringInquirer.new('development') }

  it 'deixa a agenda inteira sem DEMO_CRONS, mesmo em development' do
    allow(Rails).to receive(:env).and_return(development)

    with_modified_env(DEMO_CRONS: nil) do
      expect(described_class.ativo?).to be(false)
      expect(described_class.filtrar(agenda)).to eq(agenda)
    end
  end

  it 'deixa a agenda inteira fora de development, mesmo com DEMO_CRONS' do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))

    with_modified_env(DEMO_CRONS: 'waha_engine_capabilities_refresh_job') do
      expect(described_class.ativo?).to be(false)
      expect(described_class.filtrar(agenda)).to eq(agenda)
    end
  end

  it 'em development com DEMO_CRONS, fica só com os crons da lista' do
    allow(Rails).to receive(:env).and_return(development)

    with_modified_env(DEMO_CRONS: ' waha_engine_capabilities_refresh_job, waha_ligacoes_fim_do_toque_job ,') do
      expect(described_class.ativo?).to be(true)
      expect(described_class.filtrar(agenda).keys).to eq(%w[waha_engine_capabilities_refresh_job waha_ligacoes_fim_do_toque_job])
    end
  end

  it 'aponta como sobra só a classe dos crons fora da lista' do
    agenda_com_classes = agenda.merge('fetch_imap_email_inboxes_job' => { 'class' => 'Inboxes::FetchImapEmailInboxesJob' },
                                      'waha_engine_capabilities_refresh_job' => { 'class' => 'Waha::EngineCapabilitiesRefreshJob' })

    with_modified_env(DEMO_CRONS: 'waha_engine_capabilities_refresh_job') do
      expect(described_class.classes_fora(agenda_com_classes)).to eq(Set['Inboxes::FetchImapEmailInboxesJob'])
    end
  end
end
