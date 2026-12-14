# Quem falou por último em cada conversa (cliente × nós), agrupado por chave — em geral, o card e as conversas dele.
#
# Por que existe (#1962): quem espera resposta vinha do modelo (last_turn_owner) e só nas avaliações com IA. O
# ScoreDecayJob, que recalcula sem IA, não sabia quem estava esperando e deixava esfriar a dívida nossa. Aqui é
# dado do banco, para o lote inteiro em duas consultas, sem uma por conversa.
#
# "Real" parte do critério de Crm::Conversations::LastRealMessageAt (Message.chat: sem atividade, sem nota privada).
# Do cliente conta o `incoming`. Do nosso lado conta o `outgoing` que é resposta, no mesmo critério do waiting_since
# do próprio Chatwoot (Message#clear_waiting_since_on_outgoing_response e #human_response?):
#   - `template` (saudação, ausência, pedido de e-mail, pesquisa) não é turno de ninguém;
#   - mensagem de regra de automação ou de campanha não responde o cliente;
#   - com a passagem do robô para pessoa pendente (#1377), o robô continua falando, mas o cliente ainda espera o
#     time: ali só conta resposta de pessoa;
#   - mensagem que falhou no envio nunca chegou ao cliente (o mesmo de Crm::Memoria::Origem#foi_ao_cliente?).
#
# A conta é por conversa: o cliente que pergunta no WhatsApp continua esperando mesmo que a gente mande e-mail em
# outra conversa do card. A chave espera quando alguma conversa dela espera, desde a pergunta mais antiga que
# segue sem resposta entre essas conversas. Empate de horário desempata pelo id (ordem de gravação).
#
# Ligação (#3637): contam as últimas MAX_LIGACOES ligações encerradas de cada conversa depois da última mensagem do
# cliente, pela linha delas (Crm::Ai::Ligacoes), numa terceira leitura da mesma consulta. Atendida, é uma resposta nossa (o cliente já foi ouvido);
# feita pelo cliente sem ninguém atender, é a vez dele, como uma mensagem; a nossa que ele não atendeu não muda nada.
# A linha da ligação da API oficial é o cartão `voice_call` (#3759): conta como ligação, nunca como mensagem do cliente
# ou nossa. Conversa sem ligação: igual.
class Crm::Conversations::LastTurns
  Turn = Struct.new(:last_message_at, :customer_waiting, :waiting_since, keyword_init: true)
  Last = Struct.new(:at, :id)
  # Quantas ligações de cada conversa olhar, só as depois da última mensagem do cliente (as de antes não mudam quem
  # espera: a última fala dele vem depois delas). A mesma janela da LinhaDoTempo. A nossa sem conversa (a mesma regra de
  # Waha::Ligacoes::LinhaDeSaida.conversaram?: sem started_at e sem completed com duração) nem entra na conta: as
  # tentativas sem resposta não escondem a atendida antes delas. Quem decide atendida ou não continua sendo
  # Crm::Ai::Ligacoes; mudou a regra lá, muda aqui.
  MAX_LIGACOES = Autonomia::Agents::LinhaDoTempo::JANELA_DE_LIGACOES
  # Fora da janela, duas leituras de uma ligação cada, para as da agente de IA (por mais que sejam) não empurrarem para
  # fora o que decide a espera; o Ruby continua decidindo (Crm::Ai::Ligacoes), o SQL só garante que elas chegam.
  # Mudou a regra lá, muda aqui.
  # - a última atendida por gente (Crm::Ai::Ligacoes.por_gente?): com a passagem para pessoa pendente, só ela responde;
  # - a última do cliente que ninguém atendeu (a negação de LinhaDoTempo.conversou?): é a vez dele.
  POR_GENTE_SQL = <<~SQL.squish.freeze
    (cl.end_reason = :no_celular
     OR (cl.direction <> :saida AND cl.accepted_by_agent_id IS NOT NULL
         AND (cl.started_at IS NOT NULL OR cl.duration_seconds > 0) AND cl.status NOT IN ('no_answer', 'rejected'))
     OR (cl.direction = :saida AND NULLIF(cl.meta ->> :agente_ia, '') IS NULL
         AND (cl.started_at IS NOT NULL OR (cl.status = 'completed' AND cl.duration_seconds > 0))))
  SQL
  SEM_CONVERSA_DO_CLIENTE_SQL = <<~SQL.squish.freeze
    (cl.direction <> :saida AND cl.end_reason IS DISTINCT FROM :no_celular
     AND NOT (COALESCE(cl.started_at IS NOT NULL OR cl.duration_seconds > 0, FALSE) AND cl.status NOT IN ('no_answer', 'rejected')))
  SQL
  # As ligações da conversa que podem mudar quem espera: encerradas, com a linha pública, depois da última mensagem do
  # cliente (as de antes não mudam nada: a última fala dele vem depois delas).
  LIGACOES_SQL = <<~SQL.squish.freeze
    FROM calls cl JOIN messages m ON m.id = cl.message_id
    WHERE cl.conversation_id = c.id AND cl.account_id = c.account_id AND cl.status IN (:terminal)
      AND (m.message_type = :activity OR m.content_type = :voice_call) AND m.private = FALSE
      AND (inc.id IS NULL OR (m.created_at, m.id) > (inc.created_at, inc.id))
  SQL

  LATEST_SQL = <<~SQL.squish.freeze
    SELECT c.id, (c.additional_attributes ->> '#{ConversationBotHandoff::BOT_HANDOFF_WAITING_SINCE_KEY}') IS NOT NULL AS handoff,
           inc.created_at AS customer_at, inc.id AS customer_id, ours.created_at AS ours_at, ours.id AS ours_id,
           lig.call_ids, gente.call_id AS gente_call_id, cliente.call_id AS cliente_call_id
    FROM conversations c
    LEFT JOIN LATERAL (
      SELECT m.created_at, m.id FROM messages m
      WHERE m.conversation_id = c.id AND m.account_id = c.account_id AND m.message_type = :incoming AND m.private = FALSE
        AND m.content_type <> :voice_call
      ORDER BY m.created_at DESC, m.id DESC LIMIT 1
    ) inc ON TRUE
    LEFT JOIN LATERAL (
      SELECT m.created_at, m.id FROM messages m
      WHERE m.conversation_id = c.id AND m.account_id = c.account_id AND m.message_type = :outgoing AND m.private = FALSE
        AND m.content_type <> :voice_call AND m.status IS DISTINCT FROM :failed
      ORDER BY m.created_at DESC, m.id DESC LIMIT 1
    ) ours ON TRUE
    LEFT JOIN LATERAL (
      SELECT string_agg(x.call_id::text, ',') AS call_ids FROM (
        SELECT cl.id AS call_id #{LIGACOES_SQL}
          AND (cl.direction <> :saida OR cl.started_at IS NOT NULL OR (cl.status = 'completed' AND cl.duration_seconds > 0))
        ORDER BY m.created_at DESC, m.id DESC LIMIT :max_ligacoes
      ) x
    ) lig ON TRUE
    LEFT JOIN LATERAL (
      SELECT cl.id AS call_id #{LIGACOES_SQL} AND #{POR_GENTE_SQL}
      ORDER BY m.created_at DESC, m.id DESC LIMIT 1
    ) gente ON TRUE
    LEFT JOIN LATERAL (
      SELECT cl.id AS call_id #{LIGACOES_SQL} AND #{SEM_CONVERSA_DO_CLIENTE_SQL}
      ORDER BY m.created_at DESC, m.id DESC LIMIT 1
    ) cliente ON TRUE
    WHERE c.id IN (:ids)
  SQL

  # conversation_ids_by_key: { chave => [conversation_id, ...] } → { chave => Turn }
  def self.for(conversation_ids_by_key)
    ids = conversation_ids_by_key.values.flatten.compact.uniq
    per_conversation = ids.empty? ? {} : new(ids).per_conversation

    conversation_ids_by_key.transform_values do |conversation_ids|
      combine(conversation_ids.compact.uniq.filter_map { |id| per_conversation[id] })
    end
  end

  def self.combine(turns)
    waiting = turns.select(&:customer_waiting)
    Turn.new(last_message_at: turns.filter_map(&:last_message_at).max,
             customer_waiting: waiting.any?,
             waiting_since: waiting.filter_map(&:waiting_since).min)
  end
  private_class_method :combine

  def initialize(conversation_ids)
    @conversation_ids = conversation_ids
  end

  # Consulta 1: por conversa, a última entrada do cliente e a última saída nossa que chegou, com acesso indexado
  # (LIMIT 1 por conversa). Consulta 2, só para as conversas em que saímos depois do cliente: essas saídas, para
  # saber se alguma é resposta de verdade.
  def per_conversation
    rows = com_ligacoes(latest_rows)
    atendeu, por_mensagem = rows.partition { |row| row[:atendeu] }
    replied = replied_conversation_ids(por_mensagem.select { |row| row[:ours] && later?(row[:ours], row[:customer]) }) |
              atendeu.to_set { |row| row[:id] }

    rows.to_h { |row| [row[:id], conversation_turn(row, replied.include?(row[:id]))] }
  end

  private

  def conversation_turn(row, replied)
    customer = row[:customer]
    waiting = customer.present? && !replied
    Turn.new(last_message_at: [customer&.at, row[:ours]&.at].compact.max, customer_waiting: waiting,
             waiting_since: (customer.at if waiting))
  end

  def latest_rows
    sql = ActiveRecord::Base.sanitize_sql_array([LATEST_SQL, parametros])
    Conversation.connection.select_all(sql).map do |r|
      { id: r['id'], handoff: ActiveModel::Type::Boolean.new.cast(r['handoff']) == true,
        customer: last(r['customer_at'], r['customer_id']), ours: last(r['ours_at'], r['ours_id']),
        call_ids: (r['call_ids'].to_s.split(',').map(&:to_i) + [r['gente_call_id'], r['cliente_call_id']].compact.map(&:to_i)).uniq }
    end
  end

  def parametros
    { ids: @conversation_ids, incoming: Message.message_types[:incoming], outgoing: Message.message_types[:outgoing],
      failed: Message.statuses[:failed], activity: Message.message_types[:activity],
      voice_call: Message.content_types[:voice_call], terminal: Crm::Ai::Ligacoes.terminais,
      max_ligacoes: MAX_LIGACOES, saida: Crm::Ai::Ligacoes.ativa? ? ::Call.directions[:outgoing] : nil,
      no_celular: Autonomia::Agents::LinhaDoTempo::NO_CELULAR, agente_ia: Autonomia::Agents::LinhaDoTempo::AGENTE }
  end

  # As ligações recentes de cada conversa, lidas de uma vez (com as linhas). Primeiro, a do cliente sem ninguém atender
  # vira a última fala dele, se for mais nova; depois, a atendida mais nova que essa fala responde o cliente, e conta
  # como a nossa última, se for mais nova.
  def com_ligacoes(rows)
    ids = rows.flat_map { |row| row[:call_ids] }
    return rows if ids.empty? || !Crm::Ai::Ligacoes.ativa?

    calls = ::Call.where(id: ids).includes(:message).to_a.group_by(&:conversation_id)
    rows.each { |row| com_ligacao(row, calls.fetch(row[:id], [])) }
  end

  # Com a passagem do robô para pessoa pendente, só a ligação atendida por gente responde (Crm::Ai::Ligacoes.por_gente?),
  # como a mensagem (#reply?): a da agente de IA não tira o cliente da espera por uma pessoa.
  def com_ligacao(row, calls)
    atendidas, sem_conversa = calls.partition { |call| Crm::Ai::Ligacoes.atendida?(call) }
    do_cliente = ultima(sem_conversa.select(&:incoming?))
    row[:customer] = do_cliente if do_cliente && later?(do_cliente, row[:customer])
    atendida = ultima(atendidas)
    return if atendida.nil?

    row[:atendeu] = respondeu?(row, atendidas, atendida)
    row[:ours] = atendida if later?(atendida, row[:ours])
  end

  def respondeu?(row, atendidas, atendida)
    resposta = row[:handoff] ? ultima(atendidas.select { |call| Crm::Ai::Ligacoes.por_gente?(call) }) : atendida
    resposta.present? && later?(resposta, row[:customer])
  end

  # A linha mais nova entre essas ligações, como Last (hora e id da mensagem), ou nil.
  def ultima(calls)
    calls.map { |call| Last.new(call.message.created_at, call.message.id) }.max_by { |linha| [linha.at, linha.id] }
  end

  def last(at, id)
    return if id.nil?

    Last.new(at.is_a?(String) ? Time.find_zone('UTC').parse(at) : at, id.to_i)
  end

  # Sem cliente na conversa, ninguém espera; com cliente, saímos depois dele quando (horário, id) é maior.
  def later?(ours, customer)
    customer.nil? || ([ours.at, ours.id] <=> [customer.at, customer.id]).positive?
  end

  # Carrega só as saídas posteriores à última fala do cliente, nas conversas em que há saída depois dela, e
  # diz em quais alguma delas é resposta. O filtro é em Ruby: content_attributes é JSON gravado como texto.
  def replied_conversation_ids(rows)
    candidates = rows.select { |row| row[:customer] }
    return Set.new if candidates.empty?

    handoff = candidates.select { |row| row[:handoff] }.to_set { |row| row[:id] }
    outgoing_after_customer(candidates).select { |message| reply?(message, handoff.include?(message.conversation_id)) }
                                       .to_set(&:conversation_id)
  end

  def outgoing_after_customer(candidates)
    after = candidates.map do |row|
      ActiveRecord::Base.sanitize_sql_array(['(messages.conversation_id = ? AND (messages.created_at, messages.id) > (?, ?))',
                                             row[:id], row[:customer].at, row[:customer].id])
    end
    Message.unscoped.select(:id, :conversation_id, :sender_type, :content_attributes, :additional_attributes)
           .where(message_type: :outgoing, private: false).where.not(content_type: :voice_call)
           .where('messages.status IS DISTINCT FROM ?', Message.statuses[:failed])
           .where(after.join(' OR '))
  end

  def reply?(message, handoff)
    return false if message.content_attributes.to_h['automation_rule_id'].present? || campaign?(message)
    return true unless handoff

    message.sender_type == 'User' || message.content_attributes.to_h['external_echo'].present?
  end

  def campaign?(message)
    extra = message.additional_attributes.to_h
    extra['campaign_id'].present? || extra['whatsapp_api_campaign_id'].present?
  end
end
