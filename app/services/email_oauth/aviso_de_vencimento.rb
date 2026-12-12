# D11 (#3793): uma vez por dia, avisa os administradores da conta cujo segredo da chave da Microsoft vence nos próximos
# 30 dias: um aviso no marco dos 30 dias e outro, urgente, no dos 7. O Guia leva o aviso ao painel (conversa do Guia e,
# no urgente, sino e push). Segredo já vencido não entra: a queda da caixa já é marcada e avisada (#3794).
class EmailOauth::AvisoDeVencimento
  MARCOS = [30, 7].freeze

  def initialize(agora: Time.current)
    @agora = agora
    @hoje = agora.to_date
  end

  def call
    AccountEmailOauthApp.where(provider: 'microsoft')
                        .where("settings->>'segredo_vence_em' BETWEEN ? AND ?", @hoje.iso8601, (@hoje + MARCOS.max).iso8601)
                        .includes(:account).find_each { |app| avisar(app) }
  end

  private

  def avisar(app)
    vence_em = app.segredo_vence_em_data
    return if vence_em.nil?

    dias = (vence_em - @hoje).to_i
    marco = MARCOS.select { |limite| dias <= limite }.min
    return if marco.nil?

    Autonomia::Guide::Entrega.new(app.account, agora: @agora).segredo_do_email_vencendo!(app, vence_em, marco)
  end
end
