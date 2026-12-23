# Uma linha dos blocos "o que já fez" e "em andamento": o dia e a hora no fuso da conta e a frase, numa linha só.
class Autonomia::Guide::Memorias::Linha
  def initialize(account)
    @fuso = ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(account).to_s] || Time.zone
  end

  def montar(quando, frase, limite)
    "- #{quando.in_time_zone(@fuso).strftime('%d/%m %H:%M')} #{frase.to_s.squish.truncate(limite)}"
  end
end
