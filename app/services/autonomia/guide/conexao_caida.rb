# O aviso da caixa do Facebook, do Instagram ou do TikTok que perdeu a conexão (#4130): uma vez por queda, com o nome da
# caixa. O e-mail e o WhatsApp oficial já têm o deles (`Channel::Email#avisar_a_queda`, `Whatsapp::AccessLoss::GuideAlert`).
#
# Quem liga e desliga é a vigia padrão "Conexão caída": apagada, pausada ou silenciada, nada sai. Ela não é mais medida
# pelo `Pulso`, que só sabia dizer "1 agora", repetia todo dia e contava a caixa que nunca terminou de conectar.
module Autonomia::Guide::ConexaoCaida
  CANAIS = { 'Channel::FacebookPage' => 'Facebook', 'Channel::Instagram' => 'Instagram', 'Channel::Tiktok' => 'TikTok' }.freeze

  module_function

  # Nunca levanta: quem chama está marcando o canal como desconectado.
  def avisar!(canal)
    nome = CANAIS[canal.class.name]
    return if nome.nil? || canal.inbox.blank?

    vigia = ::Autonomia::Guide::Vigia.da_conta(canal.account).medindo.order(:id).find(&:da_conexao?)
    ::Autonomia::Guide::Entrega.new(canal.account).canal_caiu!(canal.inbox, nome, vigia.para_quem) if vigia
  rescue StandardError => e
    Rails.logger.error("[autonomia][guide][conexao_caida] #{canal.class.name}=#{canal.id} #{e.class}: #{e.message.to_s[0, 200]}")
  end
end
