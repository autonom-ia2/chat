require 'rails_helper'

# Imagem dos anúncios uma vez por dia por conexão (#1088).
RSpec.describe Crm::MetaAds::AdImagesJob do
  let(:account) { create(:account) }
  let(:connection) { create_meta_ads_insights_connection(account) }
  let(:pause_key) { Crm::MetaAds::Insights::Usage.key(connection.ad_account_id) }

  def ttl
    Redis::Alfred.with { |conn| conn.ttl(described_class.key(connection.id)) }
  end

  after do
    Redis::Alfred.delete(described_class.key(connection.id))
    Redis::Alfred.delete(described_class.new_ads_key(connection.id))
    Redis::Alfred.delete(pause_key)
  end

  it 'start: uma vez por dia por conexão' do
    expect { described_class.start(connection) }.to have_enqueued_job(described_class).with(connection.id)
    expect { described_class.start(connection) }.not_to have_enqueued_job(described_class)
    expect(ttl).to be > described_class::RETRY_AFTER.to_i
  end

  it 'start: conta pausada por limite de uso não enfileira' do
    Redis::Alfred.set(pause_key, 1, ex: 60)

    expect { described_class.start(connection) }.not_to have_enqueued_job(described_class)
  end

  it 'avisa a tela quando alguma imagem foi renovada' do
    create(:user, account: account, role: :administrator)
    allow(Crm::MetaAds::AdImages).to receive(:new).and_return(instance_double(Crm::MetaAds::AdImages, refresh!: 2))
    Redis::Alfred.delete("#{Crm::MetaAds::Insights::Broadcaster::THROTTLE_PREFIX}:#{connection.id}")

    expect { described_class.perform_now(connection.id) }.to have_enqueued_job(ActionCableBroadcastJob)
  ensure
    Redis::Alfred.delete("#{Crm::MetaAds::Insights::Broadcaster::THROTTLE_PREFIX}:#{connection.id}")
  end

  it 'quando a Meta recusa, tenta de novo em RETRY_AFTER, não no dia seguinte' do
    described_class.start(connection)
    allow(Crm::MetaAds::AdImages).to receive(:new).and_return(instance_double(Crm::MetaAds::AdImages, refresh!: nil))

    described_class.perform_now(connection.id)

    expect(ttl).to be_between(1, described_class::RETRY_AFTER.to_i)
  end

  it 'quando quebra no meio, também tenta de novo em RETRY_AFTER' do
    described_class.start(connection)
    allow(Crm::MetaAds::AdImages).to receive(:new).and_raise(ArgumentError, 'falhou')

    expect { described_class.new.perform(connection.id) }.to raise_error(ArgumentError)
    expect(ttl).to be_between(1, described_class::RETRY_AFTER.to_i)
  end

  # Anúncio que entra no painel depois da rodada do dia (#3963).
  describe '.start_for_new_ads' do
    def ad(**attributes)
      Crm::MetaAdObject.create!(account: account, meta_object_id: '120254710067060999', object_type: 'ad', name: 'Vídeo novo', **attributes)
    end

    it 'busca a imagem mesmo com a rodada do dia já feita, uma vez a cada RETRY_AFTER' do
      described_class.start(connection)
      ad

      expect { described_class.start_for_new_ads(connection) }.to have_enqueued_job(described_class).with(connection.id, only_missing: true)
      expect { described_class.start_for_new_ads(connection) }.not_to have_enqueued_job(described_class)
      expect(Redis::Alfred.with { |conn| conn.ttl(described_class.new_ads_key(connection.id)) })
        .to be_between(1, described_class::RETRY_AFTER.to_i)
    end

    it 'quando a Meta recusa, não reabre a rodada do dia' do
      described_class.start(connection)
      allow(Crm::MetaAds::AdImages).to receive(:new).with(connection, only_missing: true)
                                                    .and_return(instance_double(Crm::MetaAds::AdImages, refresh!: nil))

      described_class.perform_now(connection.id, only_missing: true)

      expect(ttl).to be > described_class::RETRY_AFTER.to_i
    end

    it 'não busca quando o anúncio já tem imagem, da Meta ou guardada do clique' do
      ad(thumbnail_url: 'https://scontent.test/capa.jpg')
      guardada = Crm::MetaAdObject.create!(account: account, meta_object_id: '120254710067061000', object_type: 'ad', name: 'Do clique')
      guardada.image.attach(io: StringIO.new('foto'), filename: 'foto.png', content_type: 'image/png')

      expect { described_class.start_for_new_ads(connection) }.not_to have_enqueued_job(described_class)
    end

    it 'não busca por conjunto, campanha, anúncio de outra conta nem com mais de um dia, nem por id que a Meta não deixou ler' do
      ad(created_at: (described_class::NEW_AD_WINDOW + 1.hour).ago)
      Crm::MetaAdObject.create!(account: account, meta_object_id: '120254710067061002', object_type: 'ad', name: nil)
      Crm::MetaAdObject.create!(account: account, meta_object_id: '120254710067062000', object_type: 'adset', name: 'Conjunto')
      Crm::MetaAdObject.create!(account: account, meta_object_id: '120254710067063000', object_type: 'campaign', name: 'Campanha')
      Crm::MetaAdObject.create!(account: create(:account), meta_object_id: '120254710067061001', object_type: 'ad', name: 'De outra')

      expect { described_class.start_for_new_ads(connection) }.not_to have_enqueued_job(described_class)
    end

    it 'conta pausada por limite de uso não busca' do
      ad
      Redis::Alfred.set(pause_key, 1, ex: 60)

      expect { described_class.start_for_new_ads(connection) }.not_to have_enqueued_job(described_class)
    end

    it 'conta que entrou em pausa depois de enfileirar não chama a Meta' do
      Redis::Alfred.set(pause_key, 1, ex: 60)
      expect(Crm::MetaAds::AdImages).not_to receive(:new)

      described_class.perform_now(connection.id, only_missing: true)
    end
  end
end
