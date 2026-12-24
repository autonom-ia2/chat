# Conexão auxiliar WhatsApp Web (WAHA) de uma caixa WhatsApp Oficial (Cloud) — chat#1067.
# A caixa Cloud continua dona da conversa; a sessão WAHA é só um segundo transporte de envio.
class WhatsappHybrid::Connection < ApplicationRecord
  self.table_name = 'whatsapp_hybrid_connections'

  # crm_follow_up: toque do follow-up de IA ou retorno agendado do CRM (a mensagem leva crm_follow_up_id).
  ORIGINS = %w[human bot automation campaign crm_follow_up].freeze
  STATUSES = %w[pending awaiting_scan connecting connected failed disconnected].freeze
  # A chave "Atender ligações" da caixa, no `provider_config` do canal (#3748, gravada pelo Waha::Ligacoes::Chave do
  # Enterprise): em coexistência a API oficial não tem Calling, e a ligação passa pela sessão auxiliar.
  CHAVE_DAS_LIGACOES = 'c2y_calls'.freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :risk_accepted_by, class_name: 'User', optional: true

  encrypts :webhook_secret if Chatwoot.encryption_configured?

  before_validation :assign_public_id, on: :create
  # Excluir a conexão (ou a caixa) desliga o aparelho no celular e apaga a sessão no motor.
  after_destroy_commit { WhatsappHybrid::TeardownSessionJob.perform_later(session_name) }
  after_commit(on: %i[create destroy]) { WhatsappHybrid::Config.forget_inbox(inbox_id) }

  validates :session_name, presence: true, uniqueness: true
  validates :inbox_id, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :rate_limit_per_minute, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 120 }
  validate :disabled_origins_are_known

  # O número de quem leu o QR Code, só os dígitos. O id pode trazer o aparelho depois de ':' (#3407), que não é parte do número.
  def self.phone_of(sessao_me)
    sessao_me.to_h['id'].to_s.split('@').first.to_s.split(':').first.to_s.delete('^0-9').presence
  end

  def risk_accepted?
    risk_accepted_at.present?
  end

  def atende_ligacoes?
    inbox.channel.try(:provider_config).to_h[CHAVE_DAS_LIGACOES] == true
  end

  # O número conectado na sessão precisa ser o mesmo da caixa Cloud. O WhatsApp guarda parte dos celulares do Brasil sem o nono
  # dígito (#3407): o mesmo celular pode vir com ou sem ele.
  def same_number?
    numero = WhatsappHybrid::SameNumberInboxes
    connected_phone.present? && numero.canonical(connected_phone) == numero.canonical(cloud_phone_digits)
  end

  def cloud_phone_digits
    inbox.channel.phone_number.to_s.delete('^0-9')
  end

  # Segredo do HMAC do webhook do motor; nasce na primeira configuração do webhook.
  def ensure_webhook_secret!
    update!(webhook_secret: SecureRandom.hex(32)) if webhook_secret.blank?
    webhook_secret
  end

  def webhook_url
    "#{Waha::Config.chatwoot_base_url}/webhooks/whatsapp_hybrid/#{public_id}"
  end

  def origin_enabled?(origin)
    disabled_origins.exclude?(origin.to_s)
  end

  # Pausada pelo administrador (#1487): a sessão está parada no motor, com o aparelho ainda vinculado.
  def paused?
    paused_at.present?
  end

  # Nós gravamos a configuração da sessão (a chave das ligações) e o motor a reinicia para aplicar: STOPPED e STARTING em
  # seguida, WORKING em ~2 s (Waha::ReinicioNosso). Nesse minuto, a parada vira "conectando", e não "desconectado": a tela não
  # assusta, e o roteador usa a API oficial enquanto isso. O aviso de queda continua agendado com a carência e só sai se a sessão
  # não voltar (12/12, #3748).
  def reiniciando?
    Waha::ReinicioNosso.ativo?(session_name)
  end

  def estado_no_reinicio(novo)
    status == 'connected' && novo == 'disconnected' && reiniciando? ? 'connecting' : novo
  end

  # Conectado → conectando/falhou é queda (sinal rápido de IP ruim, #1516), menos o "conectando" do reinício nosso. FAILED nele conta.
  def queda?(novo)
    novo == 'failed' || (novo == 'connecting' && !reiniciando?)
  end

  # Sinal rápido de IP ruim para a saúde do proxy (#1516): estava conectada e caiu. Aparelho desvinculado (QR) e pausa
  # (#1487) não contam, nem o reinício que nós pedimos (queda?), nem o celular que desconectou (#3923).
  def queda_do_proxy?(estava_conectada, novo)
    estava_conectada && !paused? && queda?(novo) && !Waha::Conexoes::EstadoDaSessao.sem_login?(inbox_id)
  end

  # Pronta para o roteador escolher o transporte Web.
  def routable?
    routable_when_connected? && status == 'connected'
  end

  # Em uso pelo roteador quando conectada.
  def routable_when_connected?
    !paused? && routing_enabled && risk_accepted? && same_number?
  end

  # O que a caixa perde quando o celular desconecta (#4130): nil quando ela atende pelo oficial e não usa o celular para nada, e
  # aí não há o que avisar. Pausada não é queda. Com o oficial também sem acesso, a caixa parou de verdade.
  def o_que_para_sem_o_celular
    return if paused?

    usos = [('respostas' if responde_pelo_celular?), ('ligacoes' if atende_ligacoes?), ('leitura' if le_pelo_celular?)].compact
    return if usos.empty?

    inbox.channel.reauthorization_required? ? 'sem_oficial' : usos.join('_e_')
  end

  private

  # Com todas as origens desmarcadas, o roteador não manda nada pelo celular (`Router#web_allowed_for?`).
  def responde_pelo_celular?
    routable_when_connected? && WhatsappHybrid::Config.routing_enabled? && (ORIGINS - disabled_origins).any?
  end

  # O texto das mensagens que a Meta entrega como "não suportadas" vem do celular, mesmo com todas as origens desmarcadas.
  def le_pelo_celular?
    routable_when_connected? && WhatsappHybrid::UnsupportedRecovery.disponivel?(inbox)
  end

  def assign_public_id
    self.public_id ||= SecureRandom.uuid
  end

  def disabled_origins_are_known
    return if (Array(disabled_origins) - ORIGINS).empty?

    errors.add(:disabled_origins, :inclusion)
  end
end
