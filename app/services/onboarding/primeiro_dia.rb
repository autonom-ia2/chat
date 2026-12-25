# O primeiro dia de quem não administra a conta (#4087, termo 5.10): a pessoa convidada para atender entra e encontra quem
# está esperando, ou a quem pedir para ser liberada. Quem pode atender e o que ela vê vêm das regras de sempre
# (`Conversations::PermissionFilterService` e, no Enterprise, a função personalizada).
class Onboarding::PrimeiroDia
  NOVA = 14.days
  # Passa por fim de semana e feriado. Quem ainda aceita resposta é o canal que diz.
  ESPERA = 7.days
  # O agente responde em segundos. Passou disso, ele não respondeu, e o cliente é dela.
  VEZ_DO_AGENTE = 5.minutes
  # Atrás de uma que ela possa responder agora: quantas por vez, e até quantas de cada ponta, porque a tela pergunta de novo
  # sozinha. A ponta nova entra porque muitas antigas podem já não aceitar resposta.
  POR_VEZ = 20
  OLHADAS = 200
  TEXTO = 240

  def self.liberada?(account, account_user)
    account.feature_enabled?(Onboarding::Montagem::NaFila::FLAG) && account_user.present? && !account_user.administrator?
  end

  def initialize(account, account_user)
    @account = account
    @account_user = account_user
    @user = account_user.user
  end

  # situacao: fora | sem_whatsapp | sem_canal | esperando | em_dia. `de_vez`: não há por que perguntar de novo.
  def to_h
    return { situacao: 'fora', de_vez: !nova? } unless nova? && atende?
    return falta_liberar unless @user.inboxes.exists?(account_id: @account.id)

    conversa = esperando
    { situacao: conversa ? 'esperando' : 'em_dia', respondeu: respondeu?, conversa: conversa }.compact
  end

  private

  def nova?
    @account_user.created_at > NOVA.ago
  end

  def atende?
    @account_user.accepts_conversations
  end

  def respondeu?
    Message.outgoing.exists?(account_id: @account.id, sender_type: 'User', sender_id: @user.id, private: false)
  end

  # Com um canal só, o pedido abre direto quem atende por ele.
  def falta_liberar
    caixas = @account.inboxes.limit(2).ids
    { situacao: caixas.empty? ? 'sem_whatsapp' : 'sem_canal', caixa_id: (caixas.first if caixas.one?), quem_ajuda: quem_ajuda }.compact
  end

  # Quem a convidou, se ainda pode colocá-la para atender; senão, o administrador que entrou por último.
  def quem_ajuda
    da_conta = @account.account_users.where(integration: false).where.not(user_id: @user.id)
    quem = da_conta.where(user_id: @account_user.inviter_id).find { |vinculo| vinculo.permission_granted?('inbox_manage') }
    quem ||= da_conta.administrator.order(Arel.sql('active_at DESC NULLS LAST')).first
    primeiro_nome(quem.user) if quem
  end

  # O e-mail no lugar do nome não serve para chamar ninguém.
  def primeiro_nome(pessoa)
    nome = pessoa.available_name.to_s.split.first
    nome unless nome.to_s.include?('@')
  end

  def esperando
    fila = na_vez.ids
    (fila.first(OLHADAS) | fila.last(OLHADAS)).each_slice(POR_VEZ) do |ids|
      na_vez.where(id: ids).includes(:contact, :inbox).to_a.each do |conversa|
        next if !conversa.can_reply? || com_o_agente?(conversa)

        mensagem = conversa.messages.incoming.where(private: false).order(:id).last
        return resumo(conversa, mensagem) if mensagem
      end
    end
    nil
  end

  # Quem espera há mais tempo primeiro: sem dono, já no nome dela, ou no nome do agente que não respondeu.
  def na_vez
    dela = Conversations::PermissionFilterService.new(@account.conversations.open, @user, @account).perform
    dela.awaiting_person.or(dela.assigned_to(@user)).or(dela.where(assignee_id: nil, waiting_since: ..VEZ_DO_AGENTE.ago))
        .where(waiting_since: ESPERA.ago..).where("NOT #{Crm::WhatsappGroupDetector.group_sql}")
        .order(:waiting_since)
  end

  def com_o_agente?(conversa)
    conversa.waiting_since > VEZ_DO_AGENTE.ago && !conversa.bot_handoff_waiting? && Autonomia::Agents::Operate.eligible_agent_inbox(conversa).present?
  end

  def resumo(conversa, mensagem)
    contato = conversa.contact
    { id: conversa.display_id, nome: contato.name.presence, telefone: contato.phone_number.presence,
      texto: mensagem.content.to_s.squish.truncate(TEXTO, separator: ' ').presence, anexo: mensagem.attachments.first&.file_type }
  end
end

Onboarding::PrimeiroDia.prepend_mod_with('Onboarding::PrimeiroDia')
