# A agente esperando uma ferramenta na ligação (#3642 A1, para todo agente com ferramenta). A prova paga de 11/12/2026
# mediu o que acontecia: a agente dizia "um momento" e ficava muda o tempo inteiro da ferramenta; aos 20 s a Ponte
# desistia, o resultado que chegava depois se perdia e o modelo chamava a equipe sem perguntar. Aqui:
#
# 1. A conversa não fica muda. Enquanto a ferramenta roda, a Ponte orienta a agente (`orientar`) a dizer, com as palavras
#    dela, que continua vendo: depois de MUDA_ANTES s de linha calada, e de MUDA_DEPOIS s depois da janela. A frase é do
#    modelo (R19); a orientação pede palavras diferentes a cada vez e proíbe dizer resultado. Nas provas (11/12, Live) a
#    agente falou ~1,5 s depois de cada orientação, sempre com outra frase, sem adivinhar nada, com a delegação aberta.
# 2. A janela de cada ferramenta (Voz::Ferramentas#espera; JANELA por padrão). Passou dela, a agente avisa uma vez que
#    está demorando: se a pessoa esperar, conta ali mesmo; se desligar, o resultado chega por escrito no WhatsApp.
# 3. O teto (o prazo da ferramenta mais uma folga, até PRAZO). Passou dele, a agente recebe DEMOROU e a conversa segue
#    livre. A thread da ferramenta continua: o que ela devolver depois é contado na ligação (contexto + orientação), ou,
#    se a ligação acabou, guardado no registro para o turno de depois mandar por escrito (Voz::DepoisDaLigacao). Nunca
#    se perde.
# 4. Nada chama a equipe por conta própria: DEMOROU diz para não chamar, e a ferramenta da equipe pede o sim do cliente.
# 5. A mesma consulta pedida de novo enquanto roda não roda duas vezes (AINDA_RODANDO). A ferramenta que escreve
#    (Bound#escreve?, a emissão) nunca roda de novo enquanto a anterior não confirmou (NAO_REPETE); a que não confirmou
#    até o fim da ligação fica "incerta", e o turno de depois chama a equipe para conferir.
#
# A ferramenta roda numa thread nossa (como `fora_do_laco`), guardada em @pendentes: a tarefa que espera por ela pode
# parar (o teto, o fim da ligação) sem levar o resultado junto. A durabilidade além do processo da ponte (deploy no meio,
# processo morto) é o PR seguinte (A2, a tarefa gravada). As orientações à agente: EsperaDaFerramenta::Falas.
module Waha::Ligacoes::Ia::EsperaDaFerramenta
  JANELA = 8
  # O teto da Ponte. A prova de 11/12 segurou a delegação do Live aberta por 40 s sem problema.
  PRAZO = 50
  FOLGA = 5
  MUDA_ANTES = 4
  MUDA_DEPOIS = 7
  # O lembrete que cairia em cima do aviso da janela não sai: as duas falas sairiam emendadas.
  PERTO_DA_JANELA = 2.5
  # No fim da ligação, quanto a Ponte ainda espera as ferramentas que estão rodando, antes do turno de depois. Cabe na
  # folga da varredura do turno esquecido (SemPonte::FOLGA, 45 s depois do fim), com a espera do motor antes.
  ESPERA_NO_FIM = 20
  SAIDA_MAX = 2_000
  # A parte que vai como contexto ao motor de voz cabe numa parte só (Voz::SessaoLive::BYTES_DA_PARTE).
  TARDIO_MAX_BYTES = 1_000
  TARDIOS = 'resultados_tardios'.freeze

  include Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas

  # `tardia`: passou do teto (a agente já recebeu DEMOROU). `superada`: o cliente mudou o pedido (outra consulta da mesma
  # ferramenta, com outros argumentos): o resultado velho não é contado nem mandado.
  Pendente = Struct.new(:chamada, :thread, :desde, :janela, :prazo, :escreve, :janela_avisada, :lembretes, :tardia,
                        :superada, keyword_init: true)

  # Como esperar esta ferramenta do dono (Tools::Bound; nil é uma das da voz): `janela`, os segundos até a agente avisar
  # que está demorando (a nativa pode declarar `janela_na_voz`); `prazo`, o teto (o prazo da própria ferramenta mais a
  # folga, até PRAZO); `escreve`, a que não pode rodar de novo (Voz::Ferramentas#espera).
  def self.da(tool)
    prazo = tool&.timeout_seconds ? [tool.timeout_seconds + FOLGA, PRAZO].min : PRAZO
    { janela: tool&.janela_na_voz || JANELA, prazo: prazo, escreve: tool&.escreve? || false }
  end

  private

  def pendentes
    @pendentes ||= {}
  end

  # Uma ferramenta rodando, dentro do teto: a agente está esperando por ela (o silêncio não conta, nada fala por cima).
  def ferramenta_rodando?
    pendentes.each_value.any? { |pendente| !pendente.tardia }
  end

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
    pendentes.delete(chamada[:id])
    Rails.logger.error("[voz] ferramenta call=#{@call_id} #{e.class}")
    [FALHOU, nil]
  ensure
    @ultima_atividade = relogio
  end

  def comecar(chamada)
    espera = fora_do_laco { @ligacao.espera_da_ferramenta(chamada[:nome]) }
    thread = Thread.new do
      Thread.current.report_on_exception = false
      Rails.application.executor.wrap { @ligacao.executar(chamada[:nome], chamada[:argumentos], chamada[:id]) }
    end
    pendentes[chamada[:id]] = Pendente.new(chamada: chamada, thread: thread, desde: relogio, janela: espera[:janela],
                                           prazo: espera[:prazo], escreve: espera[:escreve], lembretes: 0)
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
    pendentes.each_value.reject(&:superada).select { |pendente| pendente.chamada[:nome] == nome }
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
      sleep 0.5
      contar_as_tardias
      lembrar_a_espera
    end
  end

  def lembrar_a_espera
    pendente = pendentes.each_value.reject(&:tardia).min_by(&:desde)
    return if pendente.nil? || linha_ocupada?

    texto = lembrete(pendente, relogio - pendente.desde)
    return if texto.nil?

    @ultima_atividade = relogio
    para_a_voz { |voz| voz.orientar(texto) }
  end

  # A agente ou o cliente falando, ou a despedida a caminho: a orientação não sai por cima.
  def linha_ocupada?
    @despedir || @saida.tocando? || @cliente_falando
  end

  def lembrete(pendente, rodando)
    return avisar_a_janela(pendente) if !pendente.janela_avisada && rodando >= pendente.janela
    return unless lembrar?(pendente, rodando)

    lista = pendente.janela_avisada ? DEPOIS_DA_JANELA : ESPERA
    pendente.lembretes += 1
    lista[(pendente.lembretes - 1) % lista.size]
  end

  def avisar_a_janela(pendente)
    pendente.janela_avisada = true
    pendente.lembretes = 0
    JANELA_PASSOU
  end

  def lembrar?(pendente, rodando)
    calada = relogio - @ultima_atividade
    return calada >= MUDA_DEPOIS if pendente.janela_avisada

    calada >= MUDA_ANTES && pendente.janela - rodando >= PERTO_DA_JANELA
  end

  # O que passou do teto e terminou com a ligação aberta: o resultado vai como contexto (dado) e a orientação pede a
  # fala (ordem), separados. Com a despedida a caminho, fica para o fim (o turno de depois manda por escrito).
  def contar_as_tardias
    return if @despedir

    pendentes.values.select { |pendente| pendente.tardia && !pendente.thread.alive? }.each do |pendente|
      pendentes.delete(pendente.chamada[:id])
      next if pendente.superada

      contar(pendente.chamada[:nome], saida_de(pendente))
    end
  end

  def contar(nome, saida)
    texto = format(TARDIO, nome: nome, saida: saida.to_s).truncate_bytes(TARDIO_MAX_BYTES)
    para_a_voz { |voz| voz.chegou([Autonomia::Agents::Voz::ChegouNaLigacao.sistema(texto)]) }
    para_a_voz { |voz| voz.orientar(FALE_O_TARDIO) }
    Rails.logger.info("[voz] resultado tardio contado na ligação call=#{@call_id}")
  end

  # A saída de uma thread que já terminou; a que levantou é a ferramenta que falhou.
  def saida_de(pendente)
    pendente.thread.value.first
  rescue StandardError
    FALHOU
  end

  # No fim da ligação, fora do laço: o que ainda roda tem até ESPERA_NO_FIM s, e o que não chegou à agente fica no
  # registro da ligação (o turno de depois lê). Só então segue o fim (o turno de depois, o fim ruim).
  def depois_das_ferramentas
    restantes = pendentes.values.reject(&:superada)
    pendentes.clear
    guardar_tardios(restantes) if restantes.any?
    yield
  end

  def guardar_tardios(restantes)
    limite = relogio + ESPERA_NO_FIM
    restantes.each { |pendente| pendente.thread.join([limite - relogio, 0].max) }
    @ligacao.guardar_tardios(restantes.map { |pendente| tardio(pendente) })
  rescue StandardError => e
    Rails.logger.error("[voz] resultados tardios não foram guardados call=#{@call_id} #{e.class}")
  end

  def tardio(pendente)
    nome = pendente.chamada[:nome]
    return { 'ferramenta' => nome, 'estado' => pendente.escreve ? 'incerta' : 'sem_resposta' } if pendente.thread.alive?

    { 'ferramenta' => nome, 'estado' => 'saiu', 'saida' => saida_de(pendente).to_s.truncate(SAIDA_MAX) }
  end
end
