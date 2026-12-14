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
#
# #3711: a foto, o arquivo e o áudio que vão ser lidos ganham o aviso de que chegaram antes da leitura (o documento
# leva até ~20 s): o contexto vai na hora, e a fala ("chegou, deixa eu ver aqui") sai se todos estão calados, uma vez
# por sequência. Enquanto a leitura roda e até o comentário da sequência, a espera dela entra no vigia da espera da
# ferramenta (EsperaDaFerramenta#lembrar_a_espera, com os textos de Leitura): a linha nunca fica mais de ~6 s calada e,
# passada a janela, ela diz que está demorando um pouco. No comentário, ela não repete que chegou.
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
  # Depois da leitura (#3711): ela já ouviu que chegou e que a agente ia ver.
  VISTO = 'Agora, uma vez só: você terminou de ver o que o cliente mandou no WhatsApp (está na conversa). Não comece ' \
          'dizendo que chegou: vá direto ao que viu, em uma frase, seguindo a regra do que chegou (documento: confira só ' \
          'o final, um dado por vez). Se não abriu, não diga que viu nem o que é: diga só que não abriu aqui e peça o dado ' \
          'falado, sem pedir para mandar de novo. Se ele fez uma pergunta na mensagem, responda. Se ficou claro que falta ' \
          'uma parte, peça só essa parte. Não leia o texto em voz alta, nem número de documento ou de cartão.'.freeze

  private

  def vigiar_mensagens
    loop do
      sleep A_CADA
      @falou_nesta_volta = false
      recebeu = receber(chegada)
      comentar_a_sequencia if sequencia_acabou?(recebeu) && !esperar_a_fala?
      parar_a_leitura if @sequencia.nil?
      entregas.each { |novidade| avisar(novidade) }
    end
  end

  # As mensagens novas e a leitura delas. O que vai ser aberto ganha o aviso antes da leitura (#3711).
  def chegada
    novas = mensagens_novas
    return Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: [], quantas: 0, ultima_em: nil) if novas.mensagens.empty?

    abrindo(novas.a_abrir) if novas.a_abrir
    ler(novas).tap { @lendo&.lida = true }
  end

  # O contexto vai sempre (se o cliente perguntar, ela sabe); a fala, uma vez por sequência e só com todos calados.
  # Falando alguém, o vigia da espera dá a fala aos ~3,5 s de linha calada (Leitura::ESPERA).
  def abrindo(o_que)
    @lendo ||= Leitura::Espera.comecar(relogio)
    @lendo.lida = false
    para_a_voz { |voz| voz.chegou([Autonomia::Agents::Voz::ChegouNaLigacao.sistema(format(Leitura::CHEGANDO, o_que: o_que))]) }
    return if @lendo.ja_falou? || !todos_calados?

    @lendo.avisada = true
    @ultima_atividade = relogio
    falar(format(Leitura::CHEGOU, o_que: o_que))
  end

  # A leitura acabou: o lembrete dela que ainda esperava a vez na Realtime cai, para não tocar depois do resultado.
  # Devolve a leitura que estava em curso (nil sem nenhuma).
  def parar_a_leitura
    lida = @lendo
    @lendo = nil
    para_a_voz(&:esquecer_lembrete) if lida
    lida
  end

  # A espera da leitura, para o vigia da espera (EsperaDaFerramenta#lembrar_a_espera) e para o vigia do silêncio. Lida,
  # ela sai: o comentário vem na volta seguinte, e uma frase de espera a mais só atrasaria o resultado.
  def esperas = @lendo.nil? || @lendo.lida ? super : [*super, @lendo]

  # Verdadeiro quando chegou algo nesta volta.
  def receber(chegada)
    return false if chegada.itens.empty?

    para_a_voz { |voz| voz.chegou(chegada.itens) }
    Rails.logger.info("[voz] chegou na ligação call=#{@call_id} itens=#{chegada.itens.size} mensagens=#{chegada.quantas}")
    # Depois de uma leitura (até ~20 s), o teto conta do fim dela: o verso que chegou enquanto a frente era lida ainda
    # entra no mesmo comentário, e ela não pede o que já está na conversa.
    @sequencia ||= { quantas: 0, primeira_em: @lendo ? Time.current : chegada.ultima_em }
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

  # Depois de uma leitura, o comentário espera a volta seguinte enquanto a agente fala (a frase de espera) ou quando o
  # vigia da espera acabou de pedir uma fala que ainda não começou a tocar: as duas não saem emendadas (no Live a
  # orientação entra na hora), e o resultado não se perde porque ela estava falando.
  def esperar_a_fala?
    @lendo && (@saida.tocando? || (@lembrou_em && relogio - @lembrou_em < FALA_DEPOIS))
  end

  # Falando alguém, o comentário não sai: os itens já estão com a voz, e ela os usa na próxima fala.
  def comentar_a_sequencia
    quantas = @sequencia[:quantas]
    @sequencia = nil
    lida = parar_a_leitura
    return unless todos_calados?

    falar(lida ? VISTO : comentario(quantas))
  end

  def comentario(quantas) = quantas > 1 ? format(CHEGARAM, quantas: quantas) : CHEGOU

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
    Waha::Ligacoes::Ia::Ligacao::Novas.new(mensagens: [], a_abrir: nil)
  end

  # A mensagem que não deu para ler fica de fora no Ligacao#itens_da; aqui, a falha de tudo. A leitura que falhou ou
  # voltou vazia depois do aviso de que chegou vira o aviso de que não abriu (ela pede o dado falado), em vez de a
  # agente ficar sem resposta depois de dizer que ia ver.
  def ler(novas)
    lida = fora_do_laco { @ligacao.ler(novas) }
    lida.itens.empty? && @lendo ? nao_abriu_o_que_chegou(novas) : lida
  rescue StandardError => e
    Rails.logger.warn("[voz] não leu o que chegou na conversa call=#{@call_id} #{e.class}")
    @lendo ? nao_abriu_o_que_chegou(novas) : Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: [], quantas: 0, ultima_em: nil)
  end

  def nao_abriu_o_que_chegou(novas)
    aviso = Autonomia::Agents::Voz::ChegouNaLigacao.sistema(Autonomia::Agents::Voz::DocumentoNaLigacao::REGRAS[:sem_leitura])
    Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: [aviso], quantas: novas.mensagens.size, ultima_em: Time.current)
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
