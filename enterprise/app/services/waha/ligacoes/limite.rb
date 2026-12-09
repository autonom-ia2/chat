# O limite opcional de ligações feitas por dia na caixa WAHA (#3509). É da própria empresa, na aba Ligações da caixa,
# e vem desligado: sem a chave gravada, a equipe liga quantas vezes precisar. Conta só as ligações feitas pelo painel
# (as que o cliente faz nunca entram), do dia, no fuso da caixa (o do horário de atendimento). O motor não tem limite (decisão do Rodrigo).
class Waha::Ligacoes::Limite
  # Gravada em `additional_attributes` do canal, ao lado da chave de ligações (Waha::Ligacoes::Caixa::CHAVE).
  CHAVE = 'c2y_calls_limite_por_dia'.freeze
  MINIMO = 1
  MAXIMO = 999
  # O pior caso do Ligar (duas tentativas de 15 s e a consulta pelo `ref`), com folga.
  RESERVA_VALE = 90

  def initialize(inbox)
    @inbox = inbox
  end

  # Ligações por dia, ou nil quando a empresa não ligou o limite.
  def por_dia
    valor = @inbox.channel.additional_attributes.to_h[CHAVE]
    valor.is_a?(Integer) && valor.between?(MINIMO, MAXIMO) ? valor : nil
  end

  def feitas_hoje
    Call.waha.outgoing.where(inbox_id: @inbox.id).where(created_at: hoje).count
  end

  def esgotado?
    limite = por_dia
    limite.present? && feitas_hoje >= limite
  end

  # Guarda a vez desta ligação (`ref`) enquanto o motor chama: dois atendentes no último lugar do dia não passam os
  # dois. As reservas contam junto com as feitas até o registro ser gravado (`liberar`) ou vencer. Sem limite: sempre.
  def reservar(ref)
    limite = por_dia
    return true if limite.nil?

    resultado = Waha::Ligacoes::Trava.esperar("waha:ligacao:limite:trava:#{@inbox.id}") do
      agora = Time.current.to_i
      ::Redis::Alfred.zremrangebyscore(chave_das_reservas, '-inf', agora)
      livre = feitas_hoje + ::Redis::Alfred.zcount(chave_das_reservas, agora, '+inf') < limite
      if livre
        ::Redis::Alfred.zadd(chave_das_reservas, agora + RESERVA_VALE, ref.to_s)
        ::Redis::Alfred.expire(chave_das_reservas, RESERVA_VALE)
      end
      livre
    end
    resultado == true
  end

  def liberar(ref)
    ::Redis::Alfred.with { |conn| conn.zrem(chave_das_reservas, ref.to_s) }
  end

  # nil desliga; um número entre MINIMO e MAXIMO liga com esse valor.
  def mudar!(valor)
    canal = @inbox.channel
    atributos = canal.additional_attributes.to_h
    atributos = valor.nil? ? atributos.except(CHAVE) : atributos.merge(CHAVE => valor.to_i.clamp(MINIMO, MAXIMO))
    canal.update!(additional_attributes: atributos)
  end

  private

  def chave_das_reservas
    "waha:ligacao:limite:reservas:#{@inbox.id}"
  end

  def hoje
    agora = Time.current.in_time_zone(fuso)
    agora.beginning_of_day..agora.end_of_day
  end

  def fuso
    ActiveSupport::TimeZone[@inbox.timezone.to_s] || Time.zone
  end
end
