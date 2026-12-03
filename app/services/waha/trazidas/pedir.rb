# O pedido da pessoa (#3326): entra na fila e começa sozinho (Waha::Trazidas::Fila). Pedir de novo com uma já em andamento
# devolve a mesma, sem criar outra.
class Waha::Trazidas::Pedir
  def initialize(inbox, user)
    @inbox = inbox
    @user = user
    @oferta = Waha::Trazidas::Oferta.new(inbox)
    @periodo = Waha::Trazidas::Periodo.new(inbox)
  end

  def novo!(periodo:, dia: nil, grupos: false)
    recusar_se_indisponivel!
    return ativa if ativa

    intervalo = @periodo.escolhido(periodo.to_s, dia: dia)
    raise Waha::Trazidas::Recusa, 'periodo_invalido' if intervalo.nil?

    uma_por_caixa do
      Waha::Trazida.create!(account_id: @inbox.account_id, inbox: @inbox, user: @user, periodo_inicio: intervalo.inicio,
                            periodo_fim: intervalo.fim, com_grupos: grupos && @oferta.recebe_grupos?,
                            comecar_em: @periodo.comecar_em)
    end
  end

  # Continua de onde parou: o ponto e os números ficam.
  def continuar!
    recusar_se_indisponivel!
    return ativa if ativa

    parada = Waha::Trazida.ultima_da(@inbox)
    raise Waha::Trazidas::Recusa, 'nada_a_continuar' unless parada&.parou? || parada&.falhou?

    uma_por_caixa { de_volta_a_fila(parada) }
  end

  private

  # Duas pessoas continuaram juntas: a segunda encontra a importação já na fila, ou andando, e não mexe nela.
  def de_volta_a_fila(parada)
    parada.lock!
    return parada if parada.ativa?

    parada.update!(situacao: :fila, desfecho: nil, erro: nil, terminou_em: nil, comecar_em: @periodo.comecar_em, user: @user)
    parada
  end

  def recusar_se_indisponivel!
    raise Waha::Trazidas::Recusa, 'indisponivel' unless @oferta.disponivel?
  end

  def ativa
    Waha::Trazida.ativas.find_by(inbox_id: @inbox.id)
  end

  # Duas pessoas pediram juntas: vale a primeira.
  def uma_por_caixa(&)
    Waha::Trazida.transaction(requires_new: true, &)
  rescue ActiveRecord::RecordNotUnique
    ativa || raise
  end
end
