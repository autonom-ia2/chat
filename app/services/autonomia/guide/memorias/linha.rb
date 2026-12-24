# Uma linha dos blocos "o que já fez" e "em andamento": o dia e a hora no fuso da conta e a frase, numa linha só.
class Autonomia::Guide::Memorias::Linha
  def initialize(account)
    @fuso = ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(account).to_s] || Time.zone
  end

  # Sem colchetes: a frase pode trazer o nome de um contato, que gente de fora digita, e um "]" fecharia o bloco de dado.
  def montar(quando, frase, limite)
    "- #{quando.in_time_zone(@fuso).strftime('%d/%m %H:%M')} #{frase.to_s.delete('[]').squish.truncate(limite)}"
  end

  # O que a ação do cartão faz, na frase que a pessoa leu (`Acoes#descrever`). A da campanha diz para quantas pessoas vai, e
  # o nome vem ao lado: sem ele, duas campanhas do mesmo tamanho ficariam iguais.
  def frase_da_acao(turno)
    descricao = turno.acao.to_h['descricao'].to_h
    [descricao['frase'], ("Campanha: \"#{descricao['campanha']}\"." if descricao['campanha'].present?)].compact.join(' ')
  end
end
