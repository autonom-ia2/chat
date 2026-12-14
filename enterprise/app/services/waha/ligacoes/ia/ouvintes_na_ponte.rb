# Quem está ouvindo a ligação da agente na porta oficial (#3890). A porta não manda webhook: a lista chega à ponte no
# status do socket principal (`{"type":"status","call":{"listeners":[...]}}`), e a ponte a repassa ao registro da
# ligação (Waha::Ligacoes::Ouvintes). No motor WAHA, o webhook já leva a lista (Waha::Ligacoes::Status).
module Waha::Ligacoes::Ia::OuvintesNaPonte
  private

  def repassar_ouvintes(mensagem)
    lista, vez = Waha::Ligacoes::Ouvintes.do_status(mensagem)
    return if lista.nil? || lista == @ouvintes || !@ligacao.call.whatsapp?

    @ouvintes = lista
    # Um registro próprio: o da ligação é usado por outras threads da ponte (as falas, o custo) ao mesmo tempo.
    fora_do_laco { Waha::Ligacoes::Ouvintes.registrar!(Call.find(@ligacao.call.id), lista, vez: vez) }
  rescue StandardError => e
    # Quem ouve nunca derruba a ligação: o aviso perdido só atrasa o "está ouvindo" até o próximo status.
    @ouvintes = nil
    Rails.logger.warn("[voz] ponte call=#{@call_id} ouvintes não gravados #{e.class}")
  end
end
