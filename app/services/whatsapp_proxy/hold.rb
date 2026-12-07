# Caixa sem IP (#3451): com o recurso de proxy ligado, uma sessão que ainda não tem IP da Webshare (atribuição pendente)
# nunca liga. Ligada sem proxy, ela sairia pelo IP do servidor, que é o mesmo de todas as caixas.
# - Waha::Client::SemIpNaoLiga consulta `held?` antes de ligar, religar ou criar a sessão ligada: um ponto só, para todo caminho.
# - Quem cria a caixa sem IP livre grava a atribuição pendente ANTES de criar a sessão (WhatsappProxy::Assigner#mark_pending!).
# - A reconciliação (WhatsappProxy::Triage) dá o IP quando houver, e o ApplyJob grava o proxy e só então liga.
# - A tela mostra "Estamos preparando sua conexão" enquanto isso.
module WhatsappProxy::Hold
  module_function

  def held?(session_name)
    WhatsappProxy::Assigner.feature_enabled? && session_name.present? &&
      WhatsappProxy::Assignment.exists?(session_name: session_name.to_s, proxy_address: nil)
  end

  # Híbrido pausado pelo administrador (#1487): fica parado mesmo depois de ganhar o IP; só o "Retomar" liga.
  def paused?(session_name)
    WhatsappHybrid::Connection.where(session_name: session_name.to_s).where.not(paused_at: nil).exists?
  end
end
