# == Schema Information
#
# Table name: autonomia_insurance_connections
#
#  id                      :bigint           not null, primary key
#  capabilities            :jsonb            not null
#  capabilities_version    :string
#  external_account_label  :string
#  last_authenticated_at   :datetime
#  last_capability_scan_at :datetime
#  last_error              :string
#  last_healthcheck_at     :datetime
#  metadata                :jsonb            not null
#  password                :text
#  provider                :string           default("agger"), not null
#  session_expires_at      :datetime
#  session_payload         :text
#  status                  :string           default("not_configured"), not null
#  username                :text
#  username_hint           :string
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  account_id              :bigint           not null
#
# Indexes
#
#  idx_autonomia_insurance_connections_account_provider  (account_id,provider) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#
# Conexão da corretora com um provider de cotação (AGGER primeiro). Uma por conta e provider.
# A senha do portal só existe cifrada: sem ACTIVE_RECORD_ENCRYPTION_* configurado o model recusa
# gravar credencial — nunca texto puro no banco (PRD §14, regra 6 do Rodrigo).
class Autonomia::Insurance::Connection < ApplicationRecord
  self.table_name = 'autonomia_insurance_connections'

  PROVIDERS = %w[agger].freeze
  # Margem antes do vencimento em que a sessão já é considerada velha. Uma cotação leva até ~90s;
  # renovar com folga evita a sessão morrer no meio de um polling em andamento.
  SESSION_MARGIN = 5.minutes
  # Estados do PRD §9.2. `auth_required` = o portal recusou a credencial da corretora;
  # `human_required` = precisa de alguém (reservado para MFA/CAPTCHA e falha que o adapter não resolve).
  # A tela e os textos precisam cobrir exatamente esta lista — insuranceStates.spec.js falha se divergir.
  STATUSES = %w[not_configured provisioning authenticating discovering ready degraded auth_required
                human_required offline].freeze
  # Estados de PASSAGEM: duram segundos e a tela desabilita os botões enquanto eles valem. Se um
  # processo morre no meio, a conexão fica presa e o corretor não consegue nem tentar de novo — por
  # isso o healthcheck tem uma rede de segurança para eles. A tela conhece a mesma lista
  # (`insuranceContract.js`), e `insuranceStates.spec.js` falha se as duas divergirem.
  TRANSIENT_STATUSES = %w[provisioning authenticating discovering].freeze
  # A marca, em `metadata`, de que a equipe já recebeu o e-mail desta queda (#3736). Ver `Connections::AvisoAoSuporte`.
  SUPORTE_AVISADO = 'suporte_avisado'.freeze

  belongs_to :account

  # Incondicional (diferente do padrão condicional do fork): sem chaves, a validação abaixo impede
  # qualquer escrita, então nunca existe linha em texto puro para o `encrypts` tropeçar.
  encrypts :username
  encrypts :password
  # A sessão aberta no portal. Cifrada pelo mesmo motivo da senha: não é a credencial da corretora,
  # mas é um portador que dá acesso ao portal enquanto vale.
  encrypts :session_payload

  validates :provider, inclusion: { in: PROVIDERS }
  validates :status, inclusion: { in: STATUSES }
  validates :provider, uniqueness: { scope: :account_id }
  validate :credentials_require_encryption

  before_save :derive_username_hint

  scope :for_account, ->(account) { where(account: account) }

  def self.encryption_available?
    Chatwoot.encryption_configured?
  end

  def credentials_present?
    username.present? && password.present?
  end

  # A sessão guardada, como o adapter a devolveu. Blob OPACO: guardamos e devolvemos, nunca
  # interpretamos — quem sabe o que tem dentro é o adapter.
  def session
    return if session_payload.blank?

    parsed = JSON.parse(session_payload)
    parsed.is_a?(Hash) ? parsed : nil
  rescue JSON::ParserError
    nil
  end

  # Vale a pena reusar? Precisa existir E ter prazo com folga. Sem prazo informado pelo portal a
  # sessão NÃO é reusada: é melhor um login a mais do que uma cotação que morre no meio.
  def session_live?(now = Time.current)
    session.present? && session_expires_at.present? && session_expires_at > now + SESSION_MARGIN
  end

  def store_session!(payload, expires_at:, account_label: nil)
    update!(session_payload: payload.to_json, session_expires_at: expires_at,
            external_account_label: account_label.presence || external_account_label)
  end

  # Esquece a sessão. Usado quando o portal recusa o que guardamos — a próxima operação abre outra.
  def forget_session!
    update!(session_payload: nil, session_expires_at: nil)
  end

  def ready?
    status == 'ready'
  end

  # Serve às ferramentas da Lia? `ready`, ou `discovering` de uma conexão que JÁ FOI VARRIDA: a varredura
  # nova (Atualizar configuração) leva ~25 s e só troca capacidades e formulários no fim; até lá os
  # anteriores valem. Antes, só `ready` servia, e o turno que caía nessa janela dizia ao cliente que a
  # corretora não tinha conectado o AGGER (auditoria da conexão, 05/11/2026, achado 3). Sem varredura
  # anterior (`discovering` logo depois de Conectar) não há o que usar.
  def usable?
    ready? || (status == 'discovering' && last_capability_scan_at.present?)
  end

  # O que sai para o frontend/logs. Senha e login completo NUNCA — só o hint mascarado.
  def public_payload
    {
      provider: provider,
      status: status,
      username_hint: username_hint,
      external_account_label: external_account_label,
      capabilities: capabilities,
      capabilities_version: capabilities_version,
      last_error: last_error,
      last_authenticated_at: last_authenticated_at,
      last_healthcheck_at: last_healthcheck_at,
      last_capability_scan_at: last_capability_scan_at,
      session_expires_at: session_expires_at,
      encryption_available: self.class.encryption_available?,
      updated_at: updated_at,
      **diagnostico_publico
    }
  end

  # O diagnostico estruturado (criterios 1.1, 1.2, 1.6 e 4.5). Separado do resto porque ele cresce a
  # cada criterio novo, e `public_payload` nao pode virar uma lista de trinta linhas.
  #
  # O 1.5 ("a mesma conta AGGER usada em dois lugares") saiu em 11/09/2026: o unico sinal que ele
  # tinha era o aviso de sessao ativa do portal, que vem em TODO login e nao diz quem abriu a sessao.
  # Publicar era afirmar o que o dado nao sustenta. Ver `connections/session.rb`.
  def diagnostico_publico
    {
      failure: last_failure,
      evidence: last_evidence,
      layers: layers,
      insurers_pending_auth: insurers_pending_auth,
      fora_desde: fora_desde,
      recusas_seguidas: recusas_seguidas,
      equipe_avisada: equipe_avisada?
    }
  end

  # A equipe recebeu o e-mail DESTA queda, e a causa de agora continua sendo nossa (#3736). É o que deixa a tela
  # trocar "Pedir ajuda ao suporte" por "A equipe já sabe e está consertando". Se, na mesma queda, a causa passar
  # a ser da corretora (senha recusada), volta a ser falso: o que a tela pede então é a ação dela.
  def equipe_avisada?
    fora_desde.present? && suporte_avisado.to_h['fora_desde'] == fora_desde &&
      last_failure.is_a?(Hash) && last_failure['actor'] == ::Autonomia::Insurance::Connections::AvisoAoSuporte::NOSSA
  end

  # A marca do último aviso mandado à equipe: `fora_desde` da queda, `causa` e `avisado_em`.
  def suporte_avisado
    aviso = metadata.to_h[SUPORTE_AVISADO]
    aviso.is_a?(Hash) ? aviso : nil
  end

  # Desde quando a conexão está fora, isto é, sem servir às ferramentas por uma falha (#3703, S3). Gravado
  # na primeira falha e apagado quando ela volta a `ready`. `last_healthcheck_at` e `updated_at` não
  # servem: mudam a cada tentativa. É dele que a tela tira "não responde desde as 8h00" e o prazo para
  # pedir ajuda.
  def fora_desde
    metadata.to_h['fora_desde'].presence
  end

  # Quantas vezes seguidas o portal recusou a senha da corretora (`failure.cause = credential_rejected`).
  # Zera quando a conexão volta a `ready`. Fica aqui, e não na aba do navegador, para recarregar a
  # página não zerar a conta: na terceira, a tela para de oferecer a tentativa (decisão 10 da #3703).
  def recusas_seguidas
    metadata.to_h['recusas_seguidas'].to_i
  end

  # De quem e a acao nesta falha. Sem isso a tela so tem o `status`, e `auth_required` acabava
  # virando "confira sua senha" para qualquer 403 -- inclusive o de uma sessao que morreu.
  def last_failure
    metadata.to_h['last_failure'].presence
  end

  # O que foi verificado, quando e com que resultado (1.6).
  def last_evidence
    metadata.to_h['last_evidence'].presence
  end

  # As cinco camadas do 1.2. Ausente e diferente de `unknown`: ausente quer dizer que a conexao
  # nunca foi verificada por uma versao que sabe separa-las.
  def layers
    metadata.to_h['layers'].presence
  end

  # Seguradoras que recusaram a credencial que a corretora guardou NO PORTAL. Descoberto durante a
  # cotacao e trazido para ca porque e aqui que tem conserto -- nunca para o cliente final (4.5).
  def insurers_pending_auth
    metadata.to_h['insurers_pending_auth'].presence
  end

  # Registra o achado da cotação SEM sobrescrever o resto de `metadata` (a comissão mora lá).
  #
  # POR SEGURADORA, não por cotação (#3702). `recusaram` é { código => nome } das que recusaram o login
  # da corretora NESTA leitura; `resolvidas` são os códigos que, nesta leitura, chegaram a um desfecho sem
  # recusa de credencial. Só essas saem da lista. Antes, cada cotação trocava o conjunto inteiro: uma
  # cotação de Residencial, ramo em que a seguradora não entra, apagava o aviso que ela tinha deixado em
  # Automóvel, e a tela dizia que estava tudo certo.
  #
  # Escreve só quando o conjunto MUDA. A primeira versão comparava `atual.is_a?(Hash) && ...`, e
  # `nil.is_a?(Hash)` é falso — então o caminho feliz (nunca houve pendência, e continua não
  # havendo) caía direto no `update!` e gravava nil sobre nil. Como o polling passa aqui a cada 3 a
  # 21 segundos por até 7 minutos, era um UPDATE por consulta numa cotação sem problema nenhum.
  def record_insurers_pending_auth!(recusaram, resolvidas:, observed_at: Time.current)
    return if recusaram.empty? && resolvidas.empty?

    # Leitura sem lock primeiro: o caso comum é "nada mudou", e ele não pode custar um lock de linha. Mas
    # da linha de AGORA: o objeto em memória pode ser de minutos atrás (o polling dura até 7), e outra
    # cotação pode ter gravado uma recusa nesse meio-tempo. Comparado com o retrato velho, um "cotou" da
    # mesma seguradora parecia não mudar nada e deixava o aviso de pé (Codex, 11/12/2026).
    # Compara o mapa inteiro, nomes inclusive: um registro antigo, sem nomes por código, ganha o nome na
    # primeira leitura que o citar.
    reload
    return if pendencias_com(recusaram, resolvidas) == pendencias_por_codigo

    # Recalculado DENTRO do lock, com a linha relida: duas cotações da mesma conta podem passar aqui ao
    # mesmo tempo, e a conta feita sobre o retrato de antes apagaria o achado da outra.
    with_lock do
      novo = pendencia(pendencias_com(recusaram, resolvidas), observed_at)
      update!(metadata: metadata.to_h.merge('insurers_pending_auth' => novo))
    end
  end

  # MERGE de `metadata` sob lock de linha, relendo dentro dele.
  #
  # `metadata` é jsonb compartilhado — comissão, diagnóstico da conexão e seguradoras pendentes
  # moram no mesmo campo — e agora tem dois escritores concorrentes de verdade: o healthcheck, que
  # varre todas as conexões de 30 em 30 minutos com uma chamada HTTP de até 60 s, e o polling de
  # cotação, que passa aqui a cada poucos segundos. Sem lock, os dois fazem ler-alterar-gravar sobre
  # o campo INTEIRO: quem termina por último grava um retrato velho e apaga em silêncio o que o
  # outro acabou de registrar.
  #
  # `with_lock` recarrega a linha travada, então o `metadata` lido aqui dentro é o do banco, não o
  # que estava em memória desde antes da chamada HTTP.
  # O QUE O RAMO PEDE, como o adapter respondeu na última sincronização (entrega 2). É de onde a
  # ferramenta de cotação monta o formulário do especialista, sem tocar no adapter a cada turno.
  def quote_schema(product)
    metadata.to_h.dig('quote_schemas', product.to_s)
  end

  def merge_metadata!(fields)
    with_lock { update!(metadata: metadata.to_h.merge(fields)) }
  end

  # APAGA uma chave de `metadata`, sob o mesmo lock de linha do `merge_metadata!`.
  #
  # `merge` não apaga: gravar `nil` deixaria a chave lá, com `null` dentro — e chave que existe é
  # chave que alguém volta a ler. Serve para retirar do banco um retrato que uma versão anterior
  # gravou e que hoje se sabe falso (o aviso de "conta em uso", entrega 16).
  #
  # Leitura sem lock primeiro, mesmo idioma do `record_insurers_pending_auth!`: o caso comum é a
  # chave não existir, e esse caso não pode custar um lock de linha a cada login.
  def forget_metadata!(key)
    return unless metadata.to_h.key?(key)

    with_lock { update!(metadata: metadata.to_h.except(key)) }
  end

  private

  def pendencias_com(recusaram, resolvidas)
    pendencias_por_codigo.except(*resolvidas).merge(recusaram)
  end

  # { código => nome }. Registro gravado antes do #3702 não tem `by_code`, e seus `names` não estão na
  # ordem dos `codes`: os códigos ficam, com o nome desconhecido, até a próxima leitura que os cite.
  def pendencias_por_codigo
    atual = insurers_pending_auth.to_h
    return atual['by_code'].to_h if atual.key?('by_code')

    Array(atual['codes']).index_with { nil }
  end

  # `observed_at` é a hora da recusa: só anda quando chega recusa nova. Uma seguradora que voltou a cotar
  # não muda a hora em que a outra recusou.
  def pendencia(por_codigo, observed_at)
    return nil if por_codigo.empty?

    atual = insurers_pending_auth.to_h
    so_saiu = (por_codigo.keys - pendencias_por_codigo.keys).empty? && atual['observed_at'].present?
    { 'codes' => por_codigo.keys.sort, 'names' => nomes_de(por_codigo, atual), 'by_code' => por_codigo,
      'observed_at' => so_saiu ? atual['observed_at'] : observed_at.iso8601 }
  end

  # Os nomes do registro antigo não dizem de que código é cada um. Valem só enquanto nenhum código saiu;
  # depois disso a tela mostra a contagem, sem afirmar o nome de quem já voltou a cotar.
  def nomes_de(por_codigo, atual)
    nomes = por_codigo.values.compact.uniq
    return nomes unless por_codigo.values.include?(nil) && (Array(atual['codes']) - por_codigo.keys).empty?

    nomes | Array(atual['names'])
  end

  def credentials_require_encryption
    return if password.blank? && username.blank? && session_payload.blank?
    return if self.class.encryption_available?

    errors.add(:base, I18n.t('autonomia.insurance.errors.encryption_unavailable'))
  end

  def derive_username_hint
    return if username.blank?

    local, domain = username.split('@', 2)
    masked = "#{local.to_s[0, 2]}#{'*' * [local.to_s.length - 2, 2].max}"
    self.username_hint = domain ? "#{masked}@#{domain}" : masked
  end
end
