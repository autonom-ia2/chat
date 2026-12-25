# Avisa quem administra a conta quando o gasto de uma pessoa com o Guia num dia foge do normal dela (#4085). Só avisa: ninguém
# é bloqueado. Sem IA.
#
# Fora do normal: acima de US$ 1 no dia e de 3 vezes a média dos dias em que ela usou o Guia nas 4 semanas de antes. Com menos
# de 7 dias de uso ainda não há normal, e só um dia acima de US$ 5 avisa.
#
# Mede hoje e ontem: o que foi gasto depois da última passada do dia também é visto. O aviso de cada dia sai uma vez.
class Autonomia::Guide::GastoForaDoNormal
  DIAS = 28
  DIAS_PARA_COMPARAR = 7
  VEZES = 3
  PISO = 1.0
  PISO_SEM_COMPARAR = 5.0

  # Onde fica o custo de cada uso do Guia, com a pessoa: a pergunta, a tarefa em lote, a revisão de conversas e a voz.
  CUSTOS = {
    ::Autonomia::Guide::Turno => Arel.sql("(diagnostico ->> 'custo_usd')::numeric"),
    ::Autonomia::Guide::Tarefa => :custo,
    ::Autonomia::Guide::Revisao => :custo,
    ::Autonomia::Guide::SessaoDeVoz => :custo
  }.freeze

  # A chave de IA da conta (`Crm::Ai::CredentialResolver`). Sem ela a conta não paga o Guia.
  def self.chaves_das_contas = ::Integrations::Hook.account_hooks.where(app_id: 'crm_kanban_ai')

  def self.contas
    ::Account.active.where(id: chaves_das_contas.select(:account_id))
  end

  def initialize(account, agora: Time.current)
    @account = account
    @entrega = ::Autonomia::Guide::Entrega.new(account, agora: agora)
    @fuso = ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(account).to_s] || Time.zone
    @hoje = agora.in_time_zone(@fuso).to_date
  end

  def avisar!
    # O que passou do orçamento de ontem sai no resumo de hoje. O pulso também resume, mas nem toda conta tem.
    @entrega.resumir_adiados!
    @desde = paga_desde
    return if @desde.nil?

    { ontem: @hoje - 1, hoje: @hoje }.each { |quando, dia| avisar_do_dia(quando, dia) }
  end

  private

  # Desde quando a conta paga: a chave dela já guardada, e depois do último uso que saiu pela nossa. A chave guardada pode esperar
  # até servir, e nessa espera a conta segue com a nossa. O Jev fica fora: ele é sempre por nossa conta.
  def paga_desde
    guardada = ::Crm::AiUsageEvent.chave_da_conta_desde(@account.id)
    return if guardada.nil?

    nossos = ::Crm::AiUsageEvent.where(account_id: @account.id, chave: ::Crm::AiUsageEvent::CHAVE_DA_PLATAFORMA)
                                .where(created_at: comeco(@hoje - 1 - DIAS)..)
                                .where.not('model LIKE ?', "#{::Crm::AiUsageEvent::JEV}%")
    [guardada, nossos.maximum(:created_at)].compact.max
  end

  def avisar_do_dia(quando, dia)
    gastos = gastos_do_dia(dia).select { |_user_id, usd| usd > PISO }
    @account.users.where(id: gastos.keys).find_each do |user|
      gasto = gastos[user.id]
      normal = normal_de(user, dia)
      next unless gasto > (normal ? VEZES * normal : PISO_SEM_COMPARAR)

      @entrega.gasto_fora_do_normal!(user, quando, dia, gasto: gasto, normal: normal)
    end
  end

  # -> { user_id => US$ }
  def gastos_do_dia(dia)
    somas(comeco(dia)...comeco(dia + 1)) { |usos, custo| usos.group(:user_id).sum(custo) }
  end

  # A média dos dias em que a pessoa usou antes de `dia`; nil sem dias para comparar.
  def normal_de(user, dia)
    dias = somas(comeco(dia - DIAS)...comeco(dia)) do |usos, custo|
      usos.where(user_id: user.id).group_by_day(:created_at, time_zone: @fuso).sum(custo)
    end.values.select(&:positive?)
    dias.sum / dias.size if dias.size >= DIAS_PARA_COMPARAR
  end

  # O dia é o da conta, como nas memórias do Guia (`Memorias::Linha`).
  def comeco(dia) = dia.in_time_zone(@fuso)

  def somas(periodo)
    CUSTOS.map { |tabela, custo| yield tabela.where(account_id: @account.id, created_at: periodo).where(created_at: @desde..), custo }
          .each_with_object(Hash.new(0.0)) { |parte, total| parte.each { |chave, usd| total[chave] += usd.to_f } }
  end
end
