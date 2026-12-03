# Os dois pedidos do painel ao conector (#3326), assinados como os outros eventos da caixa. Levantam na falha.
class Waha::Trazidas::Entrega
  LER = 'c2y_history_pull'.freeze
  ESQUECER = 'c2y_history_forget'.freeze

  def initialize(trazida)
    @trazida = trazida
    @canal = trazida.inbox.channel
  end

  # Leia o período, da mais antiga para a mais nova, a partir de `after`, e entregue uma por vez.
  def ler!
    mandar!(LER, run: @trazida.rodada, from: @trazida.periodo_inicio.to_i, to: @trazida.periodo_fim.to_i,
                 groups: @trazida.com_grupos, after: ponto, max_file_bytes: Waha::Trazidas::Pacote::MAIOR_ARQUIVO)
  end

  # Esqueça estas mensagens do painel: elas foram desfeitas, e trazer de novo precisa criá-las.
  def esquecer!(mensagens)
    mandar!(ESQUECER, message_ids: mensagens)
  end

  private

  def ponto
    { at: @trazida.chegou_em.to_i, id: @trazida.chegou_id } if @trazida.chegou_em
  end

  def mandar!(evento, dados)
    pedido = { event: evento, import_id: @trazida.id, account: { id: @trazida.account_id }, inbox: { id: @trazida.inbox_id }, **dados }
    Waha::RichNative::MessageActionTrigger.new(@canal.webhook_url, pedido, :api_inbox_webhook, secret: @canal.secret,
                                                                                               delivery_id: SecureRandom.uuid).execute
  end
end
