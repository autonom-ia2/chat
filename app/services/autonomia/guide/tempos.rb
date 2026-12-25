# Quanto tempo cada etapa de uma resposta do Guia levou (#4082), em `Turno#diagnostico['tempos']`. Só números.
#
# Antes de encurtar a espera é preciso saber onde ela está: na fila, no preparo, em cada ida ao modelo ou nas
# ferramentas. O `Registro` acumula em memória e grava uma vez, no fim do turno.
#
# - `fila_ms`: do pedido entrar na fila até o job começar;
# - `agente_ms`, `diagnostico_ms`, `tela_ms`, `catalogo_ms`, `explicacoes_ms`, `reescrita_ms`, `anexos_ms`: as partes do preparo.
#   `reescrita_ms` é só o que se esperou por ela no fim: ela corre junto com as outras (`ReescritaAdiantada`);
# - `busca_ms`: a busca na base e a montagem do pedido, até a primeira ida sair;
# - `preparo_ms`: do começo do job até a primeira ida sair (relógio, não a soma das partes);
# - `modelo_ms`: a soma das idas; `ferramentas_ms`: o relógio entre uma ida e a seguinte (inclui gravar o consumo);
# - `resposta_ms`: a busca, as idas e as ferramentas juntas;
# - `primeira_fala_ms`, `primeira_etapa_ms`, `primeira_palavra_ms`: do começo do job até cada uma sair para a tela
#   (`AoVivo`, #4083). A fala é o que ele diz antes de consultar ("Vou olhar…"); a palavra é a da resposta;
# - `idas`: cada ida ao modelo que respondeu, com começo, duração e tokens. As ferramentas que ela pediu levam o
#   número dela em `chamadas[]['ida']`. A ida que falhou não grava consumo e aparece só dentro de `resposta_ms`.
#
# Medir nunca derruba a resposta: `medir` só lê o relógio, e a conta que pode falhar está no `to_h`.
class Autonomia::Guide::Tempos
  def initialize(enfileirado_em: nil)
    @enfileirado_em = enfileirado_em
    @comecou_em = Time.current
    @etapas = {}
    @comecos = {}
    @idas = []
    @momentos = {}
    @inicio = agora
  end

  # Mede o bloco e devolve o que ele devolveu. O erro do bloco segue; a etapa fica medida do mesmo jeito.
  def medir(etapa)
    comeco = agora
    @comecos[etapa] ||= ms_entre(@inicio, comeco)
    yield
  ensure
    @etapas["#{etapa}_ms"] = @etapas.fetch("#{etapa}_ms", 0) + ms_entre(comeco, agora)
  end

  # Um momento, contado do começo do job. Só a primeira vez conta.
  def marcar(momento)
    @momentos["#{momento}_ms"] ||= ms_entre(@inicio, agora)
  end

  # Uma ida ao modelo, pelo aviso de consumo. `terminou_em` é o relógio de antes de o consumo ser gravado.
  def ida(tokens:, latency_ms:, terminou_em:)
    ms = latency_ms.to_i
    @idas << { 'inicio_ms' => [ms_entre(@inicio, terminou_em) - ms, 0].max, 'ms' => ms, **tokens.to_h.stringify_keys }
  end

  # O número da última ida, para a ferramenta dizer quem a pediu. nil antes da primeira.
  def ida_atual
    @idas.size if @idas.any?
  end

  def to_h
    { 'fila_ms' => fila, **@etapas, **@momentos, **das_idas }.compact
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][tempos] #{e.class}")
    {}
  end

  private

  def das_idas
    return {} if @idas.empty?

    preparo = @idas.first['inicio_ms']
    { 'busca_ms' => (preparo - @comecos[:resposta] if @comecos[:resposta]), 'preparo_ms' => preparo,
      'modelo_ms' => @idas.sum { |ida| ida['ms'] }, 'ferramentas_ms' => entre_as_idas, 'idas' => @idas }
  end

  def entre_as_idas
    @idas.each_cons(2).sum { |ida, seguinte| [seguinte['inicio_ms'] - ida['inicio_ms'] - ida['ms'], 0].max }
  end

  # O relógio de quem enfileirou pode ser o de outra máquina: diferença negativa vira zero.
  def fila
    [((@comecou_em - @enfileirado_em) * 1000).round, 0].max if @enfileirado_em
  end

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def ms_entre(comeco, fim) = ((fim - comeco) * 1000).round
end
