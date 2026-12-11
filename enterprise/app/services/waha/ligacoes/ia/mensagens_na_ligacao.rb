# O cliente escreve no WhatsApp durante a ligação com a agente (#3606 C4): a Ponte olha a conversa a cada A_CADA
# segundos e põe cada mensagem nova na conversa da Realtime (Voz::ChegouNaLigacao: a leitura guardada, ou a imagem crua
# quando não há leitura). O agente de texto segura a resposta enquanto isso (Voz::NaLigacao).
#
# Por que olhar e não esperar um evento: nenhum evento de mensagem criada chega à ponte hoje (a ActionCable é por pessoa
# logada, e a fila do Redis da ponte só leva os pedidos de atendimento). Uma consulta pelo índice da conversa a cada 2 s,
# só enquanto uma ligação da agente está em curso, custa menos que um assinante novo em todo o Rails, e vê toda mensagem,
# venha ela por onde vier.
#
# Se a agente e o cliente estão calados, ela fala do que chegou; se alguém está falando, o item fica na conversa e ela o
# usa na próxima fala, sem cortar ninguém.
module Waha::Ligacoes::Ia::MensagensNaLigacao
  A_CADA = 2
  CHEGOU = 'O cliente acabou de mandar algo no WhatsApp (está na conversa). Comente com naturalidade, em uma ou duas frases, ' \
           'o que chegou e siga o assunto. Não leia o texto inteiro em voz alta.'.freeze

  private

  def vigiar_mensagens
    loop do
      sleep A_CADA
      itens = mensagens_novas
      next if itens.empty?

      itens.each { |item| enviar_ia(type: 'conversation.item.create', item: item) }
      Rails.logger.info("[voz] chegou na ligação call=#{@call_id} itens=#{itens.size}")
      enviar_ia(Autonomia::Agents::Voz::Sessao.orientar(CHEGOU)) if todos_calados?
    end
  end

  # Uma falha ao consultar a conversa não derruba a ligação: vai ao log, e a próxima volta tenta de novo.
  def mensagens_novas
    fora_do_laco { @ligacao.mensagens_novas }
  rescue StandardError => e
    Rails.logger.warn("[voz] não leu as mensagens da conversa call=#{@call_id} #{e.class}")
    []
  end

  def todos_calados?
    !(@saida.tocando? || @cliente_falando || @despedir || @ferramenta_rodando)
  end
end
