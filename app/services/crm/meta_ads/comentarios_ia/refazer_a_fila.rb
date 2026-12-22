# IA cuida dos comentários (#4010): monta de novo a fila do limite por hora (EsperaDoLimite) a partir do banco, que é onde está quem
# espera. O Redis pode se perder, e um processo pode morrer entre gravar a espera e pôr a pessoa na fila: nos dois casos ela continua
# recebendo sozinha, na ordem do comentário, e não vira trabalho do dono.
#
# A varredura chama de 5 em 5 minutos. Com o Redis de pé, a marca FEITA faz a leitura do banco acontecer uma vez por hora; sem ele, a
# marca também se foi, e a leitura é na hora. Lê conta por conta, só as que têm cuidado, pelo índice que começa em `account_id`.
class Crm::MetaAds::ComentariosIa::RefazerAFila
  ESPERA = Crm::MetaAds::ComentariosIa::EsperaDoLimite
  FEITA = "#{ESPERA::PREFIXO}::FEITA".freeze
  CADA = 1.hour

  def self.se_preciso!
    return if ESPERA.redis { |conn| conn.exists?(FEITA) }

    new.call
    ESPERA.redis { |conn| conn.set(FEITA, 1, ex: CADA.to_i) }
  end

  # Quem já está na fila fica onde está (EsperaDoLimite.por!).
  def call
    Crm::MetaAdsCommentCare.distinct.pluck(:account_id).each do |account_id|
      Crm::MetaAds::ComentariosIa::Registro.lugares_da_espera(account_id).each do |texto|
        lugar = ESPERA::Lugar.ler(texto)
        ESPERA.no_pedido!(lugar.care_id, [lugar.id]) if lugar.de_novo
        ESPERA.por!(lugar)
      end
    end
  end
end
