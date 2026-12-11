# O cliente escreve no WhatsApp durante a ligação com a agente (#3606 C4): a Ponte olha a conversa a cada A_CADA
# segundos e entrega cada mensagem nova ao motor de voz (Voz::ChegouNaLigacao: a leitura guardada, ou a imagem crua
# quando não há leitura). O agente de texto segura a resposta enquanto isso (Voz::NaLigacao).
#
# Por que olhar e não esperar um evento: nenhum evento de mensagem criada chega à ponte hoje (a ActionCable é por pessoa
# logada, e a fila do Redis da ponte só leva os pedidos de atendimento). Uma consulta pelo índice da conversa a cada 2 s,
# só enquanto uma ligação da agente está em curso, custa menos que um assinante novo em todo o Rails, e vê toda mensagem,
# venha ela por onde vier.
#
# Se a agente e o cliente estão calados, ela fala do que chegou; se alguém está falando, o item fica na conversa e ela o
# usa na próxima fala, sem cortar ninguém.
#
# #3642 M2, para a mídia ser fluida:
# - o item vai à voz assim que chega (se o cliente pergunta "chegou?", ela já sabe), mas o comentário espera SOSSEGO sem
#   mensagem nova: a frente e o verso da CNH, ou três páginas, viram um comentário só ("chegaram as duas"). Quem manda
#   sem parar ganha o comentário do que chegou em TETO_DA_SEQUENCIA, e o resto vira outra sequência;
# - o que a agente mandou por escrito chegou, foi visto ou ficou para trás (Voz::EntregaNaLigacao): o que só informa
#   vira contexto; o que dá outro caminho ao cliente vira fala se todos estão calados (senão, contexto, para a próxima
#   fala). Uma fala pedida por volta, no máximo: a segunda vira contexto.
module Waha::Ligacoes::Ia::MensagensNaLigacao
  A_CADA = 2
  # Calibrar na prova (desenho 4.5.5): a foto seguinte de uma sequência costuma chegar em 1 a 2 s.
  SOSSEGO = 3.seconds
  TETO_DA_SEQUENCIA = 10.seconds
  CHEGOU = 'O cliente acabou de mandar algo no WhatsApp (está na conversa). Comente com naturalidade, em uma ou duas frases, ' \
           'o que chegou e siga o assunto. Não leia o texto inteiro em voz alta.'.freeze
  CHEGARAM = 'O cliente acabou de mandar %<quantas>d mensagens seguidas no WhatsApp (fotos, arquivos ou textos, estão na ' \
             'conversa). Comente o conjunto uma vez só, em uma ou duas frases, como quem recebeu tudo junto ("chegaram as ' \
             'duas"), sem uma frase por foto. Se parecer faltar uma parte, como o verso do documento ou uma página, diga ' \
             'qual. Não leia o texto em voz alta.'.freeze

  private

  def vigiar_mensagens
    loop do
      sleep A_CADA
      @falou_nesta_volta = false
      receber(mensagens_novas)
      comentar_a_sequencia if sequencia_acabou?
      entregas.each { |novidade| avisar(novidade) }
    end
  end

  def receber(chegada)
    return if chegada.itens.empty?

    para_a_voz { |voz| voz.chegou(chegada.itens) }
    Rails.logger.info("[voz] chegou na ligação call=#{@call_id} itens=#{chegada.itens.size} mensagens=#{chegada.quantas}")
    @sequencia ||= { quantas: 0, primeira_em: chegada.ultima_em }
    @sequencia[:quantas] += chegada.quantas
    @sequencia[:ultima_em] = chegada.ultima_em
  end

  def sequencia_acabou?
    return false if @sequencia.nil?

    agora = Time.current
    agora - @sequencia[:ultima_em] >= SOSSEGO || agora - @sequencia[:primeira_em] >= TETO_DA_SEQUENCIA
  end

  # Falando alguém, o comentário não sai: os itens já estão com a voz, e ela os usa na próxima fala.
  def comentar_a_sequencia
    quantas = @sequencia[:quantas]
    @sequencia = nil
    falar(quantas > 1 ? format(CHEGARAM, quantas: quantas) : CHEGOU) if todos_calados?
  end

  def avisar(novidade)
    return falar(novidade.texto) if novidade.falar && todos_calados? && !@falou_nesta_volta

    para_a_voz { |voz| voz.chegou([Autonomia::Agents::Voz::ChegouNaLigacao.sistema(novidade.texto)]) }
  end

  def falar(orientacao)
    @falou_nesta_volta = true
    para_a_voz { |voz| voz.orientar(orientacao) }
  end

  # Uma falha ao consultar a conversa não derruba a ligação: vai ao log, e a próxima volta tenta de novo.
  def mensagens_novas
    fora_do_laco { @ligacao.mensagens_novas }
  rescue StandardError => e
    Rails.logger.warn("[voz] não leu as mensagens da conversa call=#{@call_id} #{e.class}")
    Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: [], quantas: 0, ultima_em: nil)
  end

  def entregas
    fora_do_laco { @ligacao.entregas }
  rescue StandardError => e
    Rails.logger.warn("[voz] não leu a entrega do que mandou por escrito call=#{@call_id} #{e.class}")
    []
  end

  def todos_calados?
    !(@saida.tocando? || @cliente_falando || @despedir || @ferramenta_rodando)
  end
end
