# Filtro "Última mensagem" da lista de conversas (#3901): `ultima_mensagem_de` e `ultima_mensagem_ate` (aaaa-mm-dd) trazem
# só as conversas cuja última mensagem do cliente ou do atendente cai entre esses dias, no `fuso` que o painel usa para
# mostrar as datas (fusoDaConta). Conta só a conversa de verdade (Message.chat): atividade (atribuição, troca de status)
# e nota interna não contam, senão uma nota de hoje numa conversa parada há meses a poria em "Hoje" (decisão do Rodrigo,
# 14/12/2026). Entra no `set_up`, depois do filtro de sempre e da visibilidade: as contagens das abas seguem o mesmo
# período. Sem os dois dias, ou com um dia inválido, nada muda.
module ConversaCanal::ConversationFinderComUltimaMensagem
  private

  def set_up
    super
    intervalo = intervalo_da_ultima_mensagem
    return unless intervalo

    # last_activity_at nunca é menor que a última mensagem: corta antes as conversas paradas, sem olhar as mensagens.
    @conversations = @conversations.where(last_activity_at: intervalo.begin..)
                                   .where(mensagens_da_conversa.where(created_at: intervalo).arel.exists)
                                   .where(mensagens_da_conversa.where(created_at: intervalo.end..).arel.exists.not)
  end

  # Mensagens do cliente ou do atendente da conversa da linha (pelo índice conversation_id, account_id, message_type,
  # created_at).
  def mensagens_da_conversa
    Message.chat.unscope(:order)
           .where('messages.conversation_id = conversations.id')
           .where('messages.account_id = conversations.account_id')
  end

  def intervalo_da_ultima_mensagem
    de = dia_do_parametro(params[:ultima_mensagem_de])
    ate = dia_do_parametro(params[:ultima_mensagem_ate])
    return unless de && ate

    zona = ActiveSupport::TimeZone[params[:fuso].to_s] || Time.zone
    primeiro, ultimo = [de, ate].minmax
    primeiro.in_time_zone(zona).beginning_of_day...(ultimo + 1).in_time_zone(zona).beginning_of_day
  end

  def dia_do_parametro(valor)
    Date.iso8601(valor.to_s)
  rescue Date::Error
    nil
  end
end
