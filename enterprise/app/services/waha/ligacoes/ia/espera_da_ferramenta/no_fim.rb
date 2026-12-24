# O fim da ligação na EsperaDaFerramenta (#3642 A1): o que ainda roda tem até ESPERA_NO_FIM s, e o que não chegou à
# agente fica no registro da ligação para o turno de depois (Voz::DepoisDaLigacao) mandar por escrito.
module Waha::Ligacoes::Ia::EsperaDaFerramenta::NoFim
  private

  # No fim da ligação, fora do laço: o que ainda roda tem até ESPERA_NO_FIM s, e o que não chegou à agente (ou foi
  # contado pouco antes do fim) fica no registro da ligação (o turno de depois lê). Só então segue o fim.
  def depois_das_ferramentas
    restantes = pendentes.values.select(&:thread).reject { |pendente| pendente.superada || ouvida?(pendente) }
    pendentes.clear
    do_apoio = tardios_do_apoio
    guardar_tardios(restantes, do_apoio) if restantes.any? || do_apoio.any?
    yield
  end

  # O que o backend do GPT-Live deixou sem fazer (EsperaDoApoio); nada no motor que chama a ferramenta direto.
  def tardios_do_apoio = []

  def guardar_tardios(restantes, do_apoio = [])
    @ligacao.esperar_tardios(Waha::Ligacoes::Ia::EsperaDaFerramenta::ESPERA_NO_FIM)
    limite = relogio + Waha::Ligacoes::Ia::EsperaDaFerramenta::ESPERA_NO_FIM
    restantes.each { |pendente| esperar_a_thread(pendente.thread, [limite - relogio, 0].max) }
    @ligacao.guardar_tardios(restantes.reject { |pendente| vai_por_escrito?(pendente) }.map { |pendente| tardio(pendente) } + do_apoio)
  rescue StandardError => e
    Rails.logger.error("[voz] resultados tardios não foram guardados call=#{@call_id} #{e.class}")
  end

  # `Thread#join` relança o erro da thread: a que falhou não derruba a gravação das outras.
  def esperar_a_thread(thread, segundos)
    thread.join(segundos)
  rescue StandardError
    thread
  end

  def tardio(pendente)
    nome = pendente.chamada[:nome]
    return { 'ferramenta' => nome, 'estado' => 'incerta' } if pendente.incerta || (pendente.escreve && pendente.thread.alive?)
    return { 'ferramenta' => nome, 'estado' => 'sem_resposta' } if pendente.thread.alive?

    saida = saida_de(pendente)
    return { 'ferramenta' => nome, 'estado' => pendente.escreve ? 'incerta' : 'falhou' } if saida.nil?

    { 'ferramenta' => nome, 'estado' => 'saiu',
      'saida' => guardavel(nome, saida.to_s.truncate(Waha::Ligacoes::Ia::EsperaDaFerramenta::SAIDA_MAX)) }
  end

  # A resposta já sai sozinha por escrito, e o turno de depois a mandaria outra vez (#4147).
  def vai_por_escrito?(pendente)
    !pendente.thread.alive? && pendente.thread.value.last == Autonomia::Agents::Voz::Ferramentas::VAI_POR_ESCRITO
  rescue StandardError
    false
  end

  # O registro da ligação é texto aberto: a ferramenta que devolve dado de uma pessoa (`cifrar_saida`) guarda a saída cifrada, e o
  # turno de depois a abre (Voz::TardioDaLigacao).
  def guardavel(nome, saida)
    ferramenta = Autonomia::Agents::Tools::Registry.find(nome)
    ferramenta.respond_to?(:cifrar_saida) ? ferramenta.cifrar_saida(saida) : saida
  end
end
