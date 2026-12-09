# O limite opcional de ligações feitas por dia na caixa WAHA (#3509). É da própria empresa, na aba Ligações da caixa,
# e vem desligado: sem a chave gravada, a equipe liga quantas vezes precisar. Conta só as ligações feitas pelo painel
# (as que o cliente faz nunca entram), do dia, no fuso da caixa (o do horário de atendimento). O motor não tem limite (decisão do Rodrigo).
class Waha::Ligacoes::Limite
  # Gravada em `additional_attributes` do canal, ao lado da chave de ligações (Waha::Ligacoes::Caixa::CHAVE).
  CHAVE = 'c2y_calls_limite_por_dia'.freeze
  MINIMO = 1
  MAXIMO = 999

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

  # nil desliga; um número entre MINIMO e MAXIMO liga com esse valor.
  def mudar!(valor)
    canal = @inbox.channel
    atributos = canal.additional_attributes.to_h
    atributos = valor.nil? ? atributos.except(CHAVE) : atributos.merge(CHAVE => valor.to_i.clamp(MINIMO, MAXIMO))
    canal.update!(additional_attributes: atributos)
  end

  private

  def hoje
    agora = Time.current.in_time_zone(fuso)
    agora.beginning_of_day..agora.end_of_day
  end

  def fuso
    ActiveSupport::TimeZone[@inbox.timezone.to_s] || Time.zone
  end
end
