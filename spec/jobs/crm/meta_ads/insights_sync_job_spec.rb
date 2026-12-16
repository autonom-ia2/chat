require 'rails_helper'

# Leitura de insights (#1073): trava solta no fim e aviso em tempo real só aos administradores.
RSpec.describe Crm::MetaAds::InsightsSyncJob do
  include_context 'with a meta ads insights connection'

  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  # Relógio fixo: o resumo diz "hoje" no fuso da conta de anúncios, e a linha da Meta é de 06/10.
  it 'lê, avisa só os administradores com o resumo e solta a trava' do
    travel_to(Time.zone.parse('2026-10-06T15:00:00-03:00')) do
      stub_meta_insights(ad_account_id, date_preset: 'today', rows: [meta_insights_row(date: '2026-10-06', spend: '42.50')])
      Crm::MetaAds::Insights::Refresh.claim(connection.id, 'today')
      admin
      agent

      expect { described_class.perform_now(connection.id, 'today') }
        .to have_enqueued_job(ActionCableBroadcastJob).with(
          [admin.pubsub_token], 'crm.meta_ads.insights_updated',
          hash_including(account_id: account.id, date: Date.new(2026, 10, 6), spend: '42.5', currency: 'BRL', conversations: 3,
                         refreshing: false)
        )
      expect(Crm::MetaAds::Insights::Refresh.running?(connection.id)).to be(false)
    end
  end

  it 'avisa a tela e solta a trava mesmo quando a Meta falha' do
    allow(Rails.logger).to receive(:warn)
    admin
    stub_meta_insights(ad_account_id, date_preset: 'today', rows: meta_graph_error(2, 'Unavailable'), status: 500)
    Crm::MetaAds::Insights::Refresh.claim(connection.id, 'today')

    expect { described_class.perform_now(connection.id, 'today') }.to have_enqueued_job(ActionCableBroadcastJob)
    expect(Crm::MetaAds::Insights::Refresh.running?(connection.id)).to be(false)
  end

  it 'pede a imagem do anúncio que a leitura de hoje acabou de trazer, com a rodada do dia já feita (#3963)' do
    Crm::MetaAds::AdImagesJob.start(connection)
    stub_meta_insights(ad_account_id, date_preset: 'today', rows: [meta_insights_row(date: Time.zone.today.iso8601, spend: '0.24')])

    expect { described_class.perform_now(connection.id, 'today') }
      .to have_enqueued_job(Crm::MetaAds::AdImagesJob).with(connection.id, only_missing: true).exactly(:once)
  ensure
    Redis::Alfred.delete(Crm::MetaAds::AdImagesJob.key(connection.id))
    Redis::Alfred.delete(Crm::MetaAds::AdImagesJob.new_ads_key(connection.id))
  end

  it 'leitura dos 3 dias não avisa a tela' do
    admin
    stub_meta_insights(ad_account_id, date_preset: 'last_3d', rows: [])
    stub_meta_insights(ad_account_id, date_preset: 'last_3d', breakdowns: 'publisher_platform,platform_position', rows: [])
    # A frequência de 7 dias (F5) vem depois do posicionamento.
    stub_request(:get, meta_graph_url("act_#{ad_account_id}/insights"))
      .with(query: hash_including('date_preset' => 'last_7d'))
      .to_return(status: 200, body: { data: [] }.to_json, headers: { 'Content-Type' => 'application/json' })

    expect { described_class.perform_now(connection.id, 'recent') }.not_to have_enqueued_job(ActionCableBroadcastJob)
  end
end
