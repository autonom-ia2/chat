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
# - o item vai à voz assim que chega (se o cliente pergunta "chegou?", ela já sabe), mas o comentário espera SOSSEGO
#   sem mensagem nova, contado numa volta que não achou nada: a frente e o verso da CNH, ou três páginas, viram um
#   comentário só. Quem manda sem parar ganha o comentário do que chegou em TETO_DA_SEQUENCIA, e o resto vira outra
#   sequência;
# - o que a agente mandou por escrito chegou, foi visto ou ficou para trás (Voz::EntregaNaLigacao): o que só informa
#   vira contexto; o que dá outro caminho ao cliente (não saiu) vira fala se todos estão calados (senão, contexto, para
#   a próxima fala). Uma fala pedida por volta, no máximo: a segunda vira contexto.
module Waha::Ligacoes::Ia::MensagensNaLigacao
  include Waha::Ligacoes::Ia::EsperaDaFerramenta

  A_CADA = 2
  # Calibrar na prova (desenho 4.5.5) com fotos da galeria no 4G durante a ligação: elas sobem uma de cada vez.
  SOSSEGO = 4.seconds
  TETO_DA_SEQUENCIA = 15.seconds
  CHEGOU = 'Agora, uma vez só: o cliente acabou de mandar algo no WhatsApp (está na conversa). Diga que chegou em uma ' \
           'frase, com um detalhe que mostre que você entendeu o que é, e siga o assunto. Se ele fez uma pergunta na ' \
           'mensagem, responda a pergunta. Se ficou claro que falta uma parte (só a frente do documento, faltou uma ' \
           'página), peça só essa parte. Não leia o texto em voz alta, nem número de documento ou de cartão.'.freeze
  CHEGARAM = 'Agora, uma vez só: o cliente acabou de mandar %<quantas>d mensagens seguidas no WhatsApp (estão na ' \
             'conversa). Comente tudo junto, uma vez só, em uma frase, como quem recebeu o pacote inteiro (por exemplo, ' \
             '"chegou tudo aqui"). Não faça uma frase por foto e não diga quantas foram se não tiver certeza. Se alguma ' \
             'mensagem for pergunta, responda a pergunta. Se ficou claro que falta uma parte (o verso do documento, uma ' \
             'página), peça só essa parte. Não leia o texto em voz alta, nem número de documento ou de cartão.'.freeze

  private

  def vigiar_mensagens
    loop do
      sleep A_CADA
      @falou_nesta_volta = false
      recebeu = receber(mensagens_novas)
      comentar_a_sequencia if sequencia_acabou?(recebeu)
      entregas.each { |novidade| avisar(novidade) }
    end
  end

  # Verdadeiro quando chegou algo nesta volta.
  def receber(chegada)
    return false if chegada.itens.empty?

    para_a_voz { |voz| voz.chegou(chegada.itens) }
    Rails.logger.info("[voz] chegou na ligação call=#{@call_id} itens=#{chegada.itens.size} mensagens=#{chegada.quantas}")
    @sequencia ||= { quantas: 0, primeira_em: chegada.ultima_em }
    @sequencia[:quantas] += chegada.quantas
    @sequencia[:ultima_em] = chegada.ultima_em
    true
  end

  # O sossego só se conta numa volta que olhou a conversa e não achou nada novo: a leitura da foto pode levar segundos
  # (ChegouNaLigacao espera a descrição), e o verso que chegou nesse meio tempo só aparece na volta seguinte.
  def sequencia_acabou?(recebeu)
    return false if @sequencia.nil?

    agora = Time.current
    return true if agora - @sequencia[:primeira_em] >= TETO_DA_SEQUENCIA

    !recebeu && agora - @sequencia[:ultima_em] >= SOSSEGO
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
    !(@saida.tocando? || @cliente_falando || @despedir || ferramenta_rodando?)
  end
end
