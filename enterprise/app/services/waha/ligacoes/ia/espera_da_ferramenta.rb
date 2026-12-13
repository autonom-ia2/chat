# A agente esperando uma ferramenta na ligação (#3642 A1, para todo agente com ferramenta). A prova paga de 11/12/2026
# mediu o que acontecia: a agente dizia "um momento" e ficava muda o tempo inteiro da ferramenta; aos 20 s a Ponte
# desistia, o resultado que chegava depois se perdia e o modelo chamava a equipe sem perguntar. Aqui:
#
# 1. A conversa não fica muda. Enquanto a ferramenta roda, a Ponte orienta a agente (`orientar`) a dizer, com as palavras
#    dela, que continua vendo: nunca mais de ~6 s calada (SILENCIO_MAX, o lembrete aos FALA_DEPOIS s do fim da última
#    fala), antes e depois da janela. A frase é do modelo (R19); a orientação pede palavras diferentes a cada vez, varia o
#    tipo depois da janela e proíbe dizer resultado. Nas provas (11/12, Live) a agente falou 1,0 a 1,8 s depois de cada
#    orientação, sempre com outra frase, sem adivinhar nada, com a delegação aberta (segura até 40 s: o PRAZO).
# 2. A janela de cada ferramenta (Voz::Ferramentas#espera; JANELA por padrão). Passou dela, a agente avisa uma vez que
#    está demorando: se a pessoa esperar, conta ali mesmo; se desligar, o resultado chega por escrito no WhatsApp.
# 3. O teto (o prazo da ferramenta mais uma folga, até PRAZO). Passou dele, a agente recebe DEMOROU e a conversa segue
#    livre. A thread da ferramenta continua: o que ela devolver depois é contado na ligação (contexto + orientação), ou,
#    se a ligação acabou, guardado no registro para o turno de depois mandar por escrito (Voz::DepoisDaLigacao). Nunca
#    se perde com o processo da ponte de pé (o processo que morre: ver o A2 abaixo).
# 4. Nada chama a equipe por conta própria: DEMOROU diz para não chamar, e a ferramenta da equipe pede o sim do cliente.
# 5. A mesma consulta pedida de novo enquanto roda não roda duas vezes (AINDA_RODANDO). A ferramenta que escreve
#    (Bound#escreve?, a emissão) nunca roda de novo enquanto a anterior não confirmou (NAO_REPETE); a que não confirmou
#    até o fim da ligação, ou falhou no meio, fica "incerta", e o turno de depois chama a equipe para conferir.
#
# A ferramenta roda numa thread nossa (como `fora_do_laco`), guardada em @pendentes: a tarefa que espera por ela pode
# parar (o teto, o fim da ligação) sem levar o resultado junto. Se o processo da ponte morre no meio (A2, #3759), a
# escrita que rodava fica no registro da ligação (Ligacao::EM_ANDAMENTO), e a varredura (SemPonte) a marca incerta; a
# consulta fica com o resumo e o turno de depois. As orientações à agente: EsperaDaFerramenta::Falas.
module Waha::Ligacoes::Ia::EsperaDaFerramenta
  JANELA = 8
  # O teto da Ponte: o que a prova de 11/12 mediu o Live segurando a delegação aberta (40 s) sem problema.
  PRAZO = 40
  FOLGA = 5
  # Durante toda a espera, antes e depois da janela, a agente nunca fica mais de ~6 s calada, contados do fim da última
  # fala dela (decisão do Rodrigo, 11/12). A fala chega 1,0 a 1,8 s depois do lembrete (prova de 11/12) e o vigia olha a
  # cada VOLTA s: o lembrete sai aos 3,5 s de linha calada, e a fala começa antes dos 6 s mesmo no pior caso. A Ponte
  # conta a linha calada do último quadro tocado (Ponte#tocar) ou da fala do cliente.
  SILENCIO_MAX = 6
  FALA_DEPOIS = 3.5
  VOLTA = 0.5
  # O lembrete que cairia em cima do aviso da janela vira o próprio aviso, adiantado: as duas falas sairiam emendadas.
  PERTO_DA_JANELA = 2.5
  # No fim da ligação, quanto a Ponte ainda espera as ferramentas que estão rodando, antes do turno de depois. Enquanto
  # espera, a varredura do turno esquecido não pede o turno (Ligacao#esperar_tardios, SemPonte#depois_esquecido).
  ESPERA_NO_FIM = 20
  # O resultado contado na ligação pouco antes do fim pode não ter sido ouvido (a fala na fila, o cliente que desligou):
  # vai também por escrito.
  OUVIDO = 10
  SAIDA_MAX = 2_000
  # A parte que vai como contexto ao motor de voz cabe numa parte só (Voz::SessaoLive::BYTES_DA_PARTE).
  TARDIO_MAX_BYTES = 1_000
  TARDIOS = 'resultados_tardios'.freeze

  include Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas
  include Waha::Ligacoes::Ia::EsperaDaFerramenta::NoFim

  # `tardia`: passou do teto (a agente já recebeu DEMOROU). `superada`: o cliente mudou o pedido (outra consulta da mesma
  # ferramenta, com outros argumentos): o resultado velho não é contado nem mandado. `contada_em`: quando o resultado
  # tardio foi contado na ligação. `incerta`: a que escreve e falhou no meio: pode ter feito o pedido.
  Pendente = Struct.new(:chamada, :thread, :desde, :janela, :prazo, :escreve, :janela_avisada, :lembretes, :tardia,
                        :superada, :contada_em, :incerta, keyword_init: true) do
    # As orientações da espera desta (a leitura do que o cliente mandou tem as dela, MensagensNaLigacao::Leitura).
    def falas = Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas
  end

  # Como esperar esta ferramenta do dono (Tools::Bound; nil é uma das da voz): `janela`, os segundos até a agente avisar
  # que está demorando; `prazo`, o teto (o prazo da própria ferramenta mais a folga, até PRAZO); `escreve`, a que não
  # pode rodar de novo enquanto não confirmar. A janela e o repetir de cada nativa: PorFerramenta.
  def self.da(tool)
    prazo = tool&.timeout_seconds ? [tool.timeout_seconds + FOLGA, PRAZO].min : PRAZO
    { janela: PorFerramenta.janela(tool), prazo: prazo, escreve: PorFerramenta.escreve?(tool) }
  end

  private

  def pendentes
    @pendentes ||= {}
  end

  # Uma ferramenta rodando, dentro do teto: a agente está esperando por ela (nada fala por cima).
  def ferramenta_rodando?
    pendentes.each_value.any? { |pendente| !pendente.tardia }
  end

  # O que a agente espera do sistema agora, cada um com desde, janela e falas: as ferramentas dentro do teto e, na Ponte,
  # a leitura do que o cliente mandou (MensagensNaLigacao#esperas, #3711). O vigia lembra a mais antiga.
  def esperas
    pendentes.each_value.reject(&:tardia)
  end

  # Esperando o sistema, o silêncio da linha não conta como cliente calado (EventosDaVoz#vigiar_silencio).
  def esperando_o_sistema? = esperas.any?

  # [saída para o modelo, ação para a Ponte], como Voz::Ferramentas#executar.
  def executar(chamada)
    repetida = repetida(chamada)
    return [repetida, nil] if repetida

    pendente = comecar(chamada)
    Async::Task.current.with_timeout(pendente.prazo) { pendente.thread.value }.tap { pendentes.delete(chamada[:id]) }
  rescue Async::TimeoutError
    pendente.tardia = true
    Rails.logger.info("[voz] ferramenta passou do teto call=#{@call_id} prazo=#{pendente.prazo}")
    [pendente.escreve ? DEMOROU_ESCREVE : DEMOROU, nil]
  rescue StandardError => e
    Rails.logger.error("[voz] ferramenta call=#{@call_id} #{e.class}")
    falhou(pendente, chamada)
  ensure
    @ultima_atividade = relogio
  end

  # A que escreve e levantou no meio pode ter feito o pedido: fica como incerta (não roda de novo, e a equipe confere
  # depois da ligação). A consulta que falhou sai da lista.
  def falhou(pendente, chamada)
    return [FALHOU, nil] unless pendente&.escreve && pendente.thread

    pendente.tardia = pendente.incerta = true
    [FALHOU_ESCREVE, nil]
  ensure
    pendentes.delete(chamada[:id]) unless pendente&.incerta
  end

  # O pendente entra na lista antes de a fibra ceder (a leitura da espera sai do laço): outra resposta que pede a mesma
  # ferramenta nesse meio já a encontra. Até saber, vale como a que escreve.
  def comecar(chamada)
    pendente = pendentes[chamada[:id]] = Pendente.new(chamada: chamada, desde: relogio, janela: JANELA, prazo: PRAZO,
                                                      escreve: true, lembretes: 0)
    pendente.janela, pendente.prazo, pendente.escreve =
      fora_do_laco { @ligacao.espera_da_ferramenta(chamada[:nome]) }.values_at(:janela, :prazo, :escreve)
    pendente.thread = Thread.new do
      Thread.current.report_on_exception = false
      Rails.application.executor.wrap { @ligacao.executar(chamada[:nome], chamada[:argumentos], chamada[:id]) }
    end
    pendente
  end

  # A mesma ferramenta já rodando: a que escreve não roda de novo enquanto não confirmar; a consulta igual, também não.
  # A consulta com outros argumentos é um pedido novo, e a velha que passou do teto fica superada.
  def repetida(chamada)
    iguais = da_mesma_ferramenta(chamada[:nome])
    return NAO_REPETE if iguais.any?(&:escreve)
    return AINDA_RODANDO if iguais.any? { |pendente| argumentos(pendente.chamada) == argumentos(chamada) }

    superar(iguais.select(&:tardia))
  end

  def da_mesma_ferramenta(nome)
    pendentes.each_value.reject { |pendente| pendente.superada || pendente.contada_em }.select { |pendente| pendente.chamada[:nome] == nome }
  end

  def superar(velhas)
    velhas.each { |pendente| pendente.superada = true }
    nil
  end

  def argumentos(chamada)
    JSON.parse(chamada[:argumentos].presence || '{}')
  rescue JSON::ParserError
    chamada[:argumentos]
  end

  # A cada meia volta: o que passou do teto e terminou é contado, e a espera de quem está dentro do teto ganha a fala.
  def vigiar_espera
    loop do
      sleep VOLTA
      contar_as_tardias
      lembrar_a_espera
    end
  end

  def lembrar_a_espera
    espera = esperas.min_by(&:desde)
    return if espera.nil? || linha_ocupada?

    texto = lembrete(espera, relogio - espera.desde)
    return if texto.nil?

    @ultima_atividade = @lembrou_em = relogio
    para_a_voz { |voz| voz.orientar(texto, lembrete: true) }
  end

  # A agente ou o cliente falando, ou a despedida a caminho: a orientação não sai por cima.
  def linha_ocupada?
    @despedir || @saida.tocando? || @cliente_falando
  end

  def lembrete(espera, rodando)
    falta = espera.janela - rodando
    return avisar_a_janela(espera) if !espera.janela_avisada && (falta <= 0 || (calada? && falta < PERTO_DA_JANELA))
    return unless calada?

    lista = espera.janela_avisada ? espera.falas::DEPOIS_DA_JANELA : espera.falas::ESPERA
    espera.lembretes += 1
    lista[(espera.lembretes - 1) % lista.size]
  end

  def avisar_a_janela(espera)
    espera.janela_avisada = true
    espera.lembretes = 0
    espera.falas::JANELA_PASSOU
  end

  def calada? = relogio - @ultima_atividade >= FALA_DEPOIS

  # O que passou do teto e terminou com a ligação aberta: o resultado vai como contexto (dado) e a orientação pede a
  # fala (ordem), separados. Fica na lista por OUVIDO s (pode não ter sido ouvido se a ligação acabar logo). Com a
  # despedida a caminho, fica para o fim (o turno de depois manda por escrito).
  def contar_as_tardias
    return if @despedir

    pendentes.values.select { |pendente| chegou_tarde?(pendente) }.each { |pendente| contar_ou_soltar(pendente) }
  end

  def chegou_tarde?(pendente) = pendente.tardia && !pendente.incerta && !pendente.thread.alive?

  # A contada há mais de OUVIDO s já foi ouvida, e a superada não conta: saem da lista. A que escreve e falhou depois do
  # teto pode ter feito o pedido: fica incerta (não roda de novo, a equipe confere no fim).
  def contar_ou_soltar(pendente)
    return pendentes.delete(pendente.chamada[:id]) if pendente.superada || ouvida?(pendente)
    return if pendente.contada_em

    saida = saida_de(pendente)
    return pendente.incerta = true if saida.nil? && pendente.escreve

    pendente.contada_em = relogio
    contar(pendente.chamada[:nome], saida || FALHOU)
  end

  def ouvida?(pendente) = pendente.contada_em && relogio - pendente.contada_em > OUVIDO

  def contar(nome, saida)
    saida = JSON.generate(saida.to_s.truncate_bytes(TARDIO_MAX_BYTES - 200))
    texto = format(TARDIO, nome: nome, saida: saida).truncate_bytes(TARDIO_MAX_BYTES)
    para_a_voz { |voz| voz.chegou([Autonomia::Agents::Voz::ChegouNaLigacao.sistema(texto)]) }
    para_a_voz { |voz| voz.orientar(FALE_O_TARDIO) }
    Rails.logger.info("[voz] resultado tardio contado na ligação call=#{@call_id}")
  end

  # A saída de uma thread que já terminou; nil quando ela levantou (a ferramenta falhou).
  def saida_de(pendente)
    pendente.thread.value.first
  rescue StandardError => e
    Rails.logger.error("[voz] ferramenta falhou depois do teto call=#{@call_id} #{e.class}")
    nil
  end
end
