# Como a conversa fica depois que a importação termina (#3326), calculado sem gravar nada:
# - nova: resolvida. Se a última mensagem é do cliente, aberta e não lida;
# - que já existia: a situação só muda se estava resolvida e o cliente ficou sem resposta no período. Aí volta aberta e não lida;
# - visto da equipe até a nossa última resposta trazida; a última atividade e a primeira resposta, na data delas;
# - espera do cliente nunca começa numa data antiga: estouraria o prazo e a regra com atraso;
# - a que fica aberta sem resposta, ou de que a importação tirou a espera, fica quieta (Waha::Trazida::QUIETA): o encerramento
#   automático passaria a alcançá-la pela data antiga, e escreveria ao cliente.
#
# `base` é a conversa como estava antes da importação. Contato bloqueado não abre conversa, como ao vivo.
class Waha::Trazidas::Retrato
  COLUNAS = %w[status status_changed_at last_activity_at agent_last_seen_at assignee_last_seen_at first_reply_created_at
               waiting_since].freeze
  MARCAS = [Waha::Trazida::QUIETA, Conversation::WAHA_RESOLUTION_CYCLE_STARTED_AT_KEY].freeze

  # O que a importação pode mudar numa conversa, em valores que o JSON guarda e devolve iguais.
  def self.de(conversa)
    COLUNAS.index_with { |coluna| valor(conversa[coluna]) }.merge('marcas' => conversa.additional_attributes.to_h.slice(*MARCAS))
  end

  def self.valor(atual)
    atual.respond_to?(:iso8601) ? atual.utc.iso8601(6) : atual
  end

  # Só colunas, sem callback: nenhum evento, nenhum aviso, nenhuma distribuição.
  def self.gravar!(conversa, retrato)
    colunas = COLUNAS.index_with { |coluna| Conversation.type_for_attribute(coluna).cast(retrato[coluna]) }
    marcas = conversa.additional_attributes.to_h.except(*MARCAS).merge(retrato['marcas'])
    conversa.update_columns(colunas.merge('additional_attributes' => marcas, 'updated_at' => Time.current)) # rubocop:disable Rails/SkipsModelValidations
  end

  # Numa rodada anterior, esta importação já abriu a conversa (`aberta_em`), ou já a arrumou até esta mensagem trazida e depois
  # alguém mexeu nela (`arrumada_ate`).
  def initialize(conversa, trazida, base:, aberta_em: nil, arrumada_ate: 0)
    @conversa = conversa
    @trazida = trazida
    @base = base
    @aberta_em = aberta_em
    @arrumada_ate = arrumada_ate
  end

  def novo
    @base.merge(
      'status' => abre? ? 'open' : @base['status'],
      'status_changed_at' => abre? ? aberta_em : @base['status_changed_at'],
      'last_activity_at' => texto(ultima_atividade),
      'agent_last_seen_at' => texto(visto('agent_last_seen_at', nunca: nossa&.created_at)),
      'assignee_last_seen_at' => texto(visto('assignee_last_seen_at', nunca: nil)),
      'first_reply_created_at' => @base['first_reply_created_at'] || texto(trazidas.outgoing.reorder(:created_at, :id).first&.created_at),
      'waiting_since' => texto(espera),
      'marcas' => marcas
    )
  end

  # A última fala é do cliente, veio na importação, e ninguém respondeu.
  def sem_resposta?
    ultima.present? && ultima.incoming? && da_importacao?(ultima) && !@conversa.contact&.blocked?
  end

  private

  def ultima
    return @ultima if defined?(@ultima)

    @ultima = falas.reorder(created_at: :desc, id: :desc).first
  end

  # Sem resposta, e a equipe ainda não teve a chance de ver: é o que abre a conversa e a deixa não lida.
  def esperando?
    sem_resposta? && ultima.id > @arrumada_ate
  end

  # Nota, atividade e mensagem automática da caixa não são fala de ninguém, e a que falhou não chegou.
  def falas
    @conversa.messages.where(private: false, message_type: %i[incoming outgoing])
             .where('messages.status IS DISTINCT FROM ?', Message.statuses[:failed])
  end

  def trazidas
    falas.importadas(@trazida.id)
  end

  def da_importacao?(mensagem)
    mensagem.additional_attributes.to_h[Waha::Trazida::CHAVE] == @trazida.id
  end

  def abre?
    esperando? && @base['status'] == 'resolved'
  end

  def aberta_em
    @aberta_em ||= texto(Time.current)
  end

  def ultima_atividade
    [hora('last_activity_at'), trazidas.reorder(created_at: :desc).first&.created_at].compact.max
  end

  # A nossa última resposta que veio na importação.
  def nossa
    return @nossa if defined?(@nossa)

    @nossa = trazidas.outgoing.reorder(created_at: :desc, id: :desc).first
  end

  # O que veio e já tinha resposta conta como visto. Sem resposta, o visto para logo antes da primeira que ficou esperando.
  def visto(coluna, nunca:)
    atual = hora(coluna)
    vista = atual ? [atual, nossa&.created_at].compact.max : nunca
    vista && esperando? ? [vista, primeira_esperando.created_at - 1.second].min : vista
  end

  def primeira_esperando
    resposta = falas.outgoing.reorder(created_at: :desc).first
    novas = trazidas.incoming.where('messages.id > ?', @arrumada_ate)
    esperando = resposta ? novas.where('messages.created_at > ?', resposta.created_at) : novas
    esperando.reorder(:created_at, :id).first || novas.reorder(created_at: :desc, id: :desc).first
  end

  # Na conversa que já esperava, uma resposta nossa trazida encerra a espera, e vale a próxima mensagem ao vivo depois dela.
  def espera
    return @espera if defined?(@espera)

    atual = hora('waiting_since')
    return @espera = atual if atual.nil? || nossa.nil? || nossa.created_at <= atual

    @espera = falas.sem_importadas.incoming.where('messages.created_at > ?', nossa.created_at).reorder(:created_at, :id).first&.created_at
  end

  def quieta?
    sem_resposta? || (hora('waiting_since').present? && espera.nil?) || ja_quieta?
  end

  # Desde a última vez que foi arrumada, ninguém falou.
  def ja_quieta?
    @base['marcas'][Waha::Trazida::QUIETA].present? && @base['marcas'][Waha::Trazida::QUIETA] == hora('last_activity_at').to_i
  end

  def marcas
    marcas = @base['marcas'].except(Waha::Trazida::QUIETA)
    marcas = marcas.merge(Waha::Trazida::QUIETA => ultima_atividade.to_i) if quieta?
    marcas = marcas.merge(Conversation::WAHA_RESOLUTION_CYCLE_STARTED_AT_KEY => aberta_em) if abre? && @conversa.waha_single_conversation?
    marcas
  end

  def hora(coluna)
    @base[coluna] && Time.zone.parse(@base[coluna])
  end

  def texto(hora)
    self.class.valor(hora)
  end
end
