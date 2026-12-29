# Passar a conversa para quem não está na caixa dela (#4085): a plataforma aceita calada, e a conversa não aparece na
# lista da pessoa, que fica sem atender. O Guia recebe o fato junto do "feito" e resolve o que faltou. Não recusa nada.
#
# Quem administra vê todas as caixas. O time da conversa só deixa abri-la pelo link: na lista vale a caixa
# (`Conversations::PermissionFilterService`).
class Autonomia::Guide::ForaDaCaixa
  UMA = 'POST conversations/:conversation_id/assignments'.freeze
  VARIAS = 'POST bulk_actions'.freeze
  ROBO = 'AgentBot'.freeze
  # Os números que cabem no aviso; o resto vai só na contagem.
  MAX_NUMEROS = 20

  # `quem_pede`: em várias de uma vez, a plataforma só passa as que essa pessoa alcança. `valores`: o corpo como a plataforma
  # o recebe (`Conferencia#valores`). -> o texto para o modelo, ou nil.
  def self.aviso(account, quem_pede, acao, caminho, valores)
    return unless [UMA, VARIAS].include?(acao.to_s)

    new(account, quem_pede, caminho.to_h.with_indifferent_access, valores.to_h.with_indifferent_access).aviso
  rescue StandardError => e
    # O aviso que falha não pode impedir o que a pessoa pediu.
    Rails.logger.error("[autonomia][guide][fora_da_caixa] account=#{account.id} #{e.class}: #{e.message}")
    nil
  end

  def initialize(account, quem_pede, caminho, valores)
    @account = account
    @quem_pede = quem_pede
    @caminho = caminho
    @valores = valores
  end

  def aviso
    return if pessoa.nil? || administra? || faltam.empty?

    caixas = @account.inboxes.where(id: faltam.keys).pluck(:id, :name).to_h
    partes = faltam.map { |id, numeros| "caixa \"#{caixas[id]}\" (inbox_id #{id}): #{quais(numeros)}" }
    "#{pessoa.name} (user_id #{pessoa.id}) não está na caixa destas conversas, então elas não aparecem na lista de conversas " \
      "dessa pessoa. #{partes.join('; ')}. `POST inbox_members`, com inbox_id e user_ids, põe na caixa sem tirar ninguém."
  end

  private

  def pessoa
    return if uma? && @valores[:assignee_type].to_s == ROBO

    @pessoa ||= @account.users.find_by(id: quem) if quem.present?
  end

  def uma? = @caminho.key?(:conversation_id)

  # Em massa, os números também podem ser de contatos (`BulkActionsController#normalized_type`).
  def quem
    return @valores[:assignee_id] if uma?

    @valores.dig(:fields, :assignee_id) if @valores[:type].to_s.camelize == 'Conversation'
  end

  def administra? = @account.account_users.find_by(user_id: pessoa.id).administrator?

  # { caixa em que a pessoa não está => os números das conversas }
  def faltam
    @faltam ||= conversas.where.not(inbox_id: pessoa.inbox_members.select(:inbox_id)).order(:display_id)
                         .pluck(:inbox_id, :display_id).group_by(&:first).transform_values { |pares| pares.map(&:last) }
  end

  def conversas
    return @account.conversations.where(display_id: @caminho[:conversation_id]) if uma?

    ::Conversations::PermissionFilterService.new(@account.conversations.where(display_id: @valores[:ids]), @quem_pede, @account).perform
  end

  def quais(numeros)
    resto = numeros.size - MAX_NUMEROS
    "conversas #{numeros.first(MAX_NUMEROS).join(', ')}#{" e mais #{resto}" if resto.positive?}"
  end
end
