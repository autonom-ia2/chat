# A ação começou e ninguém anotou o fim (#4083): o que o banco diz dela, sem executar nada.
#
# Só a mensagem ao cliente se confere com certeza: ou ela está na conversa, ou não está. Qualquer outra saída no mesmo
# intervalo (a do robô, a de um colega) deixa a dúvida, e dúvida nunca vira "não foi feita": a pessoa pediria de novo.
# Do resto, a pessoa vê na tela certa (`tela`).
class Autonomia::Guide::ConferenciaDaAcao
  MENSAGEM = 'POST conversations/:conversation_id/messages'.freeze
  CONVERSA_NOVA = 'POST conversations'.freeze

  # Quando a ação começou, no diagnóstico do turno.
  COMECOU_EM = 'acao_comecou_em'.freeze

  # A tela de cada assunto, pelo começo da rota da ação.
  TELAS = { 'conversations' => 'home', 'contacts' => 'contacts_dashboard_index', 'inboxes' => 'settings_inbox_list',
            'labels' => 'labels_list', 'agents' => 'agent_list', 'seus_posts' => 'seus_posts_index',
            'campaigns' => 'campaigns_journey_index', 'whatsapp_api_campaigns' => 'campaigns_journey_index',
            'email_campaigns' => 'campaigns_journey_index', 'webhooks' => 'settings_integrations_webhook' }.freeze

  def initialize(account:, user:, acao:, dados:, turno: nil)
    @account = account
    @user = user
    @acao = acao.to_s
    @caminho = (dados[:caminho] || {}).to_h.with_indifferent_access
    @corpo = ::Autonomia::Guide::Formatos::Conferencia.new(acao, dados[:corpo]).valores.with_indifferent_access
    @turno = turno
    @desde = turno && Time.zone.parse(turno.diagnostico.to_h[COMECOU_EM].to_s)
  end

  def estado
    return ::Autonomia::Guide::AcaoConfirmada::SEM_CERTEZA if @desde.nil? || conversas.nil? || texto.blank? || !saida?
    return ::Autonomia::Guide::AcaoConfirmada::NAO_FEITA if saidas.none?

    return ::Autonomia::Guide::Turno::ACAO_FEITA if saidas.exists?(sender: @user, content: texto, private: privada?)

    ::Autonomia::Guide::AcaoConfirmada::SEM_CERTEZA
  end

  # No formato dos botões de tela do Guia; nil quando não há uma tela certa.
  def tela
    return destino('inbox_conversation', conversation_id: conversa_da_acao) if conversa_da_acao
    return destino('contacts_edit', contactId: contato_da_acao) if contato_da_acao

    Array(@turno&.navegacoes).first || tela_do_assunto
  end

  private

  def conversas
    return @account.conversations.where(display_id: @caminho[:conversation_id]) if @acao == MENSAGEM

    @account.conversations.where(contact_id: @corpo[:contact_id]) if @acao == CONVERSA_NOVA && @corpo[:contact_id].present?
  end

  def saidas
    @account.messages.where(conversation_id: conversas.select(:id), created_at: @desde..).where.not(message_type: %i[incoming activity])
  end

  def mensagem = @acao == MENSAGEM ? @corpo : (@corpo[:message] || {}).to_h.with_indifferent_access

  def texto = mensagem[:content].to_s

  # A nota interna com o mesmo texto não é a mensagem que o cliente recebe.
  def privada? = ActiveModel::Type::Boolean.new.cast(mensagem[:private]) == true

  # A caixa de API também registra o que o cliente escreveu.
  def saida? = [nil, '', 'outgoing'].include?(mensagem[:message_type])

  def conversa_da_acao
    @caminho[:conversation_id].presence || (@caminho[:id].presence if @acao.include?(' conversations/:id'))
  end

  def contato_da_acao
    @caminho[:contact_id].presence || (@acao == CONVERSA_NOVA && @corpo[:contact_id].presence) ||
      (@caminho[:id].presence if @acao.include?(' contacts/:id'))
  end

  def tela_do_assunto
    rota = TELAS[@acao.split.last.to_s.split('/').first]
    destino(rota) if rota
  end

  def destino(rota, **params) = { 'route_name' => rota, 'params' => params.transform_values(&:to_s).stringify_keys, 'highlight' => nil }
end
