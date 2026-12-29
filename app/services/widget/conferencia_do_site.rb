# #3930 — a conferência do código do chat no site, pedida pela tela enquanto o chat não aparece. Só o pedido, o estado e os
# limites, tudo no Redis e com validade; quem abre a página é o Widget::PaginaDoSite, no Widget::ConferirSiteJob.
#
# A chave é do canal E do endereço gravado nele: trocou o endereço, o resultado do antigo deixa de existir para a tela.
# O estado vale pouco de propósito. "conferindo" some sozinho se o job morrer ou a fila demorar, e o resultado some antes
# de a pessoa voltar do site, para a conferência seguinte olhar a página de novo.
class Widget::ConferenciaDoSite
  CONFERINDO = 'conferindo'.freeze
  SEM_CONFERENCIA = 'sem_conferencia'.freeze
  LIMITE = 'limite'.freeze

  # A fila mais o prazo da leitura (Widget::PaginaDoSite::PRAZO).
  ESPERA = 60.seconds
  # A tela consulta a cada 2 s: 10 s bastam para ela ler, e quem pede de novo logo depois ganha uma leitura nova.
  VALIDADE_DO_RESULTADO = 10.seconds

  # Cada conferência faz o servidor abrir uma página de fora.
  JANELA = 10.minutes
  POR_CANAL = 10
  POR_CONTA = 30

  # Fora dos apps conectados (`Guide::SoNaTelaDosModulos`): é da tela de conectar, e a resposta vem segundos depois.
  FORA_DOS_APPS = ['POST inboxes/:inbox_id/conferencia_do_site', 'GET inboxes/:inbox_id/conferencia_do_site'].freeze

  def initialize(web_widget)
    @web_widget = web_widget
  end

  # CONFERINDO, um dos resultados do Widget::PaginaDoSite ou SEM_CONFERENCIA (ninguém pediu, ou já venceu).
  def estado
    Redis::Alfred.get(chave).to_s.split(':').first || SEM_CONFERENCIA
  end

  # Uma conferência por vez em cada endereço: com uma em andamento, ou um resultado ainda válido, devolve o que há.
  def pedir
    pedido = SecureRandom.uuid
    reservado = Redis::Alfred.set(chave, marca(pedido), nx: true, ex: ESPERA.to_i)
    return estado unless reservado
    return LIMITE unless dentro_dos_limites?

    na_fila = Widget::ConferirSiteJob.perform_later(@web_widget.id, pedido)
    CONFERINDO
  ensure
    # Sem o job, ninguém soltaria o pedido, e a tela esperaria por nada.
    desistir(pedido) if reservado && !na_fila
  end

  # O pedido ainda é o que a tela espera? Não é se venceu, se outro tomou o lugar ou se o endereço do canal mudou.
  def esperando?(pedido)
    Redis::Alfred.get(chave) == marca(pedido)
  end

  def registrar(pedido, resultado)
    Redis::Alfred.set(chave, resultado, ex: VALIDADE_DO_RESULTADO.to_i) if esperando?(pedido)
  end

  # Solta o pedido que não terminou; depois de `registrar`, não faz nada.
  def desistir(pedido)
    Redis::Alfred.delete_if_equals(chave, marca(pedido))
  end

  private

  def dentro_dos_limites?
    cabe?("canal:#{@web_widget.id}", POR_CANAL) && cabe?("conta:#{@web_widget.account_id}", POR_CONTA)
  end

  def cabe?(dono, maximo)
    janela = Time.current.to_i / JANELA.to_i
    chave_do_limite = "WIDGET::CONFERENCIA_DO_SITE::LIMITE::#{dono}:#{janela}"
    pedidos = Redis::Alfred.incr(chave_do_limite)
    Redis::Alfred.expire(chave_do_limite, JANELA.to_i) if pedidos == 1
    pedidos <= maximo
  end

  def marca(pedido)
    "#{CONFERINDO}:#{pedido}"
  end

  def chave
    "WIDGET::CONFERENCIA_DO_SITE::#{@web_widget.id}::#{Digest::SHA256.hexdigest(@web_widget.website_url.to_s)}"
  end
end
