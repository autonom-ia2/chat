# Caixa sem IP (#3451): com o recurso de proxy ligado, uma sessão que ainda não tem IP da Webshare no motor nunca liga.
# Ligada sem proxy, ela sairia pelo IP do servidor, que é o mesmo de todas as caixas.
# - Espera = atribuição pendente, ou com o IP que a reconciliação acabou de dar e o motor ainda não recebeu (a troca guardou o
#   estado de antes, e ele era pendente). A reconciliação grava o IP na tabela antes de o ApplyJob escrever no motor.
# - Waha::Client::SemIpNaoLiga consulta `held?` antes de ligar, religar ou criar a sessão ligada: um ponto só, para todo caminho.
# - Quem cria a caixa sem IP grava a espera ANTES de criar a sessão (`wait!`).
# - A reconciliação (WhatsappProxy::Triage) dá o IP quando houver, e o ApplyJob grava o proxy, confere e só então liga.
# - A tela mostra "Estamos preparando sua conexão" enquanto isso.
module WhatsappProxy::Hold
  WAITING = 'proxy_address IS NULL OR (previous_pool IS NOT NULL AND previous_proxy_address IS NULL)'.freeze
  NO_IP = { proxy_address: nil, proxy_port: nil, webshare_proxy_id: nil, credential_digest: nil }.freeze

  module_function

  def held?(session_name)
    WhatsappProxy::Assigner.feature_enabled? && session_name.present? &&
      WhatsappProxy::Assignment.where(session_name: session_name.to_s).where(WAITING).exists?
  end

  def waiting?(assignment)
    assignment.pending? || (assignment.awaiting_confirmation? && assignment.previous_proxy_address.blank?)
  end

  # A sessão vai nascer sem proxy: grava a espera. Atribuição que ainda aponta para um IP da Webshare (que sumiu do plano, ou a
  # Webshare não respondeu) volta a pendente, senão a sessão nasceria ligada sem IP. Proxy posto à mão fica como está.
  def wait!(assigner, session_name)
    return unless assigner.enabled?

    WhatsappProxy::Assignment.exclusively do
      WhatsappProxy::Assignment.where(session_name: session_name).where.not(webshare_proxy_id: nil)
                               .find_each { |assignment| assignment.update!(NO_IP.merge(WhatsappProxy::Assignment::FORGET_PREVIOUS)) }
    end
    assigner.mark_pending!(session_name)
  end

  # Híbrido pausado pelo administrador (#1487): fica parado mesmo depois de ganhar o IP; só o "Retomar" liga.
  def paused?(session_name)
    WhatsappHybrid::Connection.where(session_name: session_name.to_s).where.not(paused_at: nil).exists?
  end
end
