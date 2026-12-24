# Avisa quem administra a conta quando o gasto de uma pessoa com o Guia, hoje, foge do normal dela (#4085). Só avisa: ninguém
# é bloqueado. Sem IA.
#
# Fora do normal: acima de US$ 1 no dia e de 3 vezes a média dos dias em que ela usou o Guia nas últimas 4 semanas. Com menos
# de 7 dias de uso ainda não há normal, e só um dia acima de US$ 5 avisa.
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

  # As contas em que alguém usou o Guia nas últimas 24 horas.
  def self.contas
    ::Account.active.where(id: CUSTOS.keys.flat_map { |tabela| tabela.where(created_at: 1.day.ago..).distinct.pluck(:account_id) }.uniq)
  end

  def initialize(account, agora: Time.current)
    @account = account
    @agora = agora.in_time_zone(fuso)
  end

  def avisar!
    return unless paga_a_propria_ia?

    gastos = hoje.select { |_user_id, usd| usd > PISO }
    @account.users.where(id: gastos.keys).find_each do |user|
      gasto = gastos[user.id]
      dias = dias_de_uso(user)
      normal = dias.sum / dias.size if dias.size >= DIAS_PARA_COMPARAR
      next unless normal ? gasto > VEZES * normal : gasto > PISO_SEM_COMPARAR

      ::Autonomia::Guide::Entrega.new(@account).gasto_fora_do_normal!(user, @agora.to_date, gasto: gasto, normal: normal)
    end
  end

  private

  # O dia é o da conta, como nas memórias do Guia (`Memorias::Linha`).
  def fuso
    ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(@account).to_s] || Time.zone
  end

  # Na nossa chave o gasto não é da conta.
  def paga_a_propria_ia?
    ::Crm::Ai::CredentialResolver.new(account: @account).resolve&.dig(:source) == :hook
  end

  # -> { user_id => US$ }
  def hoje
    somas(@agora.beginning_of_day..) { |usos, custo| usos.group(:user_id).sum(custo) }
  end

  # O gasto de cada dia em que a pessoa usou, sem o de hoje.
  def dias_de_uso(user)
    inicio = @agora.beginning_of_day
    somas((inicio - DIAS.days)...inicio) do |usos, custo|
      usos.where(user_id: user.id).group_by_day(:created_at, time_zone: @agora.time_zone).sum(custo)
    end.values.select(&:positive?)
  end

  def somas(periodo)
    CUSTOS.map { |tabela, custo| yield tabela.where(account_id: @account.id, created_at: periodo), custo }
          .each_with_object(Hash.new(0.0)) { |parte, total| parte.each { |chave, usd| total[chave] += usd.to_f } }
  end
end
