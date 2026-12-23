# O aviso da caixa do Facebook, do Instagram ou do TikTok que perdeu a conexão (#4130): uma vez por queda, com o nome da
# caixa. O e-mail e o WhatsApp oficial já têm o deles (`Channel::Email#avisar_a_queda`, `Whatsapp::AccessLoss::GuideAlert`).
#
# Quem liga e desliga é a vigia padrão "Conexão caída": apagada, pausada ou silenciada, nada sai. Ela não é mais medida
# pelo `Pulso`, que só sabia dizer "1 agora", repetia todo dia e contava a caixa que nunca terminou de conectar.
#
# A marca no Redis é gravada com SET NX só quando há a quem avisar, e sai na reconexão ou quando a entrega falha. A caixa
# ainda caída e sem marca é avisada pelo próximo pulso: a vigia voltou a valer, ou a entrega da hora não deu certo.
module Autonomia::Guide::ConexaoCaida
  CANAIS = { 'Channel::FacebookPage' => 'Facebook', 'Channel::Instagram' => 'Instagram', 'Channel::Tiktok' => 'TikTok' }.freeze

  module_function

  # Nunca levanta: quem chama está marcando o canal como desconectado.
  def avisar!(canal)
    nome = CANAIS[canal.class.name]
    return if nome.nil? || canal.inbox.blank?

    vigia = vigia_ligada(canal.account)
    return unless vigia && ::Redis::Alfred.set(marca(canal), 1, nx: true)

    voltou!(canal) unless entregou?(canal, nome, vigia)
  rescue StandardError => e
    falhou(canal, e)
  end

  def avisar_as_que_faltam!(account)
    return unless vigia_ligada(account)

    account.inboxes.where(channel_type: CANAIS.keys).includes(:channel).find_each do |inbox|
      avisar!(inbox.channel) if inbox.channel&.reauthorization_required?
    end
  end

  # A próxima queda avisa de novo.
  def voltou!(canal)
    ::Redis::Alfred.delete(marca(canal)) if CANAIS.key?(canal.class.name)
  end

  def entregou?(canal, nome, vigia)
    ::Autonomia::Guide::Entrega.new(canal.account).canal_caiu!(canal.inbox, nome, vigia).any?
  rescue StandardError => e
    falhou(canal, e)
    false
  end

  def falhou(canal, erro)
    Rails.logger.error("[autonomia][guide][conexao_caida] #{canal.class.name}=#{canal.id} #{erro.class}: #{erro.message.to_s[0, 200]}")
  end

  def vigia_ligada(account)
    ::Autonomia::Guide::Vigia.da_conta(account).medindo.order(:id).find(&:da_conexao?)
  end

  def marca(canal)
    format(::Redis::Alfred::CHANNEL_DISCONNECT_WARNED, obj_type: canal.class.table_name.singularize, obj_id: canal.id)
  end
end
