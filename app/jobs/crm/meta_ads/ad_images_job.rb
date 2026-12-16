# Renova a imagem dos anúncios de uma conexão (#1088). Ver Crm::MetaAds::AdImages.
#
# Uma vez por dia por conexão (DAILY_KEY): na rodada das 4h e na primeira abertura da tela no dia. Se a leitura
# falha (Meta recusou, erro no meio), a chave passa a valer só RETRY_AFTER: a próxima abertura da tela depois disso
# tenta de novo, em vez de esperar o dia seguinte. Conta pausada por limite de uso não enfileira. Avisa a tela
# aberta quando termina.
#
# O anúncio que entra no painel depois da rodada do dia não espera a seguinte (#3963): a leitura do gasto que o trouxe
# chama `start_for_new_ads`, que busca a imagem na hora enquanto houver anúncio das últimas NEW_AD_WINDOW sem imagem, no
# máximo uma vez por RETRY_AFTER. Passada a janela, um anúncio a que a Meta não dá imagem fica só com a rodada do dia.
# Essa busca só olha anúncio sem imagem (`only_missing`) e não mexe na chave do dia.
class Crm::MetaAds::AdImagesJob < ApplicationJob
  queue_as :low

  DAILY_KEY = 'crm:meta_ads:ad_images'.freeze
  EVERY = 1.day
  RETRY_AFTER = 30.minutes
  NEW_AD_WINDOW = 1.day

  def self.start(connection)
    return false if Crm::MetaAds::Insights::Usage.paused?(connection.ad_account_id)
    return false unless Redis::Alfred.set(key(connection.id), 1, nx: true, ex: EVERY.to_i)

    perform_later(connection.id)
    true
  end

  def self.start_for_new_ads(connection)
    return false if Crm::MetaAds::Insights::Usage.paused?(connection.ad_account_id)
    return false unless new_ads_without_image?(connection)
    return false unless Redis::Alfred.set(new_ads_key(connection.id), 1, nx: true, ex: RETRY_AFTER.to_i)

    perform_later(connection.id, only_missing: true)
    true
  end

  def self.key(connection_id)
    "#{DAILY_KEY}:#{connection_id}"
  end

  def self.new_ads_key(connection_id)
    "#{DAILY_KEY}:new:#{connection_id}"
  end

  # Linha sem nome é o cache negativo do NameResolver (id que a Meta não deixou ler), não anúncio novo.
  def self.new_ads_without_image?(connection)
    Crm::MetaAdObject.where(account_id: connection.account_id, object_type: 'ad', thumbnail_url: nil, created_at: NEW_AD_WINDOW.ago..)
                     .where.not(name: nil).where.missing(:image_attachment).exists?
  end
  private_class_method :new_ads_without_image?

  def perform(connection_id, only_missing: false)
    connection = Crm::MetaAdsConnection.find_by(id: connection_id)
    return if connection.blank?
    return retry_soon(connection_id, only_missing) if Crm::MetaAds::Insights::Usage.paused?(connection.ad_account_id)

    refreshed = Crm::MetaAds::AdImages.new(connection, only_missing: only_missing).refresh!
    return retry_soon(connection_id, only_missing) if refreshed.nil?

    Crm::MetaAds::Insights::Broadcaster.broadcast_throttled(connection) if refreshed.positive?
  rescue StandardError
    retry_soon(connection_id, only_missing)
    raise
  end

  private

  # A busca do anúncio novo já tem a própria chave de RETRY_AFTER.
  def retry_soon(connection_id, only_missing)
    return if only_missing

    Redis::Alfred.set(self.class.key(connection_id), 1, ex: RETRY_AFTER.to_i)
  end
end
