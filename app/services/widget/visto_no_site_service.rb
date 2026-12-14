# #3687 e #3753 (A) — o chat do site carregou numa página: avisa o canal onde (só a origem, "https://loja.com.br") e
# quando, e se o código colado lá traz o botão do chat escrito nele. A tela do canal mostra "visto no seu site" e, só aos
# sites com o botão no código, avisa que a escolha do painel pode não mudar o site até colarem o código novo.
#
# Roda no caminho do iframe, a cada página vista: aqui só há o Redis. Duas travas, e o sinal só passa com as duas:
# - por canal, origem e jeito do código (INTERVALO): a mesma página vista de novo não grava de novo, e não gasta a
#   trava do canal;
# - por canal (TETO_DO_CANAL): no máximo um sinal por minuto por canal, venha de que origem vier. O token do chat é
#   público, e origens inventadas não multiplicam as escritas. Perdeu para ela? A trava da origem é solta, e a próxima
#   visita daquela origem (o código novo colado, por exemplo) tenta de novo.
# O banco (a central de ajuda, a gravação) fica no Widget::VistoNoSiteJob, fora do tempo de resposta do chat.
# O endereço completo da página nunca é guardado (pode trazer dado do visitante); só a origem.
# É um sinal: falhar aqui nunca pode derrubar o chat no site do cliente.
class Widget::VistoNoSiteService
  INTERVALO = 10.minutes
  TETO_DO_CANAL = 1.minute
  # O que o SDK manda em `cw_bubble`: o código do site traz o botão escrito (`code`) ou deixa o canal decidir (`channel`).
  # Sem o parâmetro (SDK antigo em cache, janela solta do chat), não sabemos.
  BOTAO_NO_CODIGO = { 'code' => true, 'channel' => false }.freeze
  PORTAS_PADRAO = { 'http' => 80, 'https' => 443 }.freeze
  TAMANHO_MAXIMO = 255

  # `pagina`: a origem que o SDK manda (`cw_origin`, `window.location.origin`) ou, no SDK antigo, o `Referer` do iframe.
  # O SDK manda a origem porque site com `Referrer-Policy: no-referrer` não manda o Referer, e nunca seria visto.
  # `esquema_do_chat`: o da própria página do chat (`/widget`). Domínio permitido sem esquema vale só para ele, como no CSP.
  def initialize(web_widget:, pagina:, botao:, esquema_do_chat: 'https')
    @web_widget = web_widget
    @pagina = pagina
    @botao_no_codigo = BOTAO_NO_CODIGO[botao]
    @esquema_do_chat = esquema_do_chat
  end

  def perform
    origem = origem_da_pagina
    return if origem.blank? || !pode_abrir_aqui?(origem)

    da_origem = "#{@web_widget.id}::#{@botao_no_codigo.inspect}::#{Digest::SHA256.hexdigest(origem)[0, 16]}"
    return unless trava(da_origem, INTERVALO)
    return unless vez_do_canal?(da_origem)

    Widget::VistoNoSiteJob.perform_later(@web_widget.id, origem, @botao_no_codigo, Time.current.to_i)
  rescue StandardError => e
    Rails.logger.warn("[VistoNoSite] canal #{@web_widget&.id}: #{e.class}")
  end

  private

  # Sem a vez do canal (outro sinal no último minuto, ou o Redis falhou no meio), a trava da origem é solta: a próxima
  # visita dela tenta de novo, em vez de ficar calada pelos dez minutos.
  def vez_do_canal?(da_origem)
    conseguiu = trava(@web_widget.id.to_s, TETO_DO_CANAL)
    Redis::Alfred.delete(chave(da_origem)) unless conseguiu
    conseguiu
  rescue StandardError
    Redis::Alfred.delete(chave(da_origem))
    raise
  end

  def trava(nome, tempo)
    Redis::Alfred.set(chave(nome), 1, nx: true, ex: tempo)
  end

  def chave(nome)
    "WIDGET::VISTO_NO_SITE::#{nome}"
  end

  def origem_da_pagina
    uri = URI.parse(@pagina.to_s)
    return unless PORTAS_PADRAO.key?(uri.scheme) && uri.host.present?

    origem = "#{uri.scheme}://#{uri.host}"
    origem += ":#{uri.port}" unless uri.port == PORTAS_PADRAO[uri.scheme]
    origem if origem.length <= TAMANHO_MAXIMO
  rescue URI::InvalidURIError
    nil
  end

  # Com domínios permitidos, o navegador só abre o chat neles (frame-ancestors): fora deles, o chat não apareceu, e
  # contar a visita diria que está funcionando. Mesma regra do CSP para esquema, domínio e porta: "loja.com.br" vale no
  # esquema do chat e na porta padrão; "*.loja.com.br" para os de baixo; "loja.com.br:8443" ou ":*" para outra porta.
  def pode_abrir_aqui?(origem)
    permitidos = @web_widget.allowed_domains.to_s.split(',').map(&:strip).compact_blank
    return true if permitidos.empty?

    uri = URI.parse(origem)
    permitidos.any? { |permitido| combina?(uri, permitido) }
  end

  def combina?(uri, permitido)
    return true if permitido == '*'

    esquema, resto = permitido.include?('://') ? permitido.split('://', 2) : [nil, permitido]
    host, porta = resto.split('/').first.to_s.split(':', 2)
    esquema_combina?(uri.scheme, esquema) && host_combina?(uri.host, host.to_s) && porta_combina?(uri, porta)
  end

  # Sem esquema, vale o do chat (o http aceita também o https). Com esquema, o mesmo, ou o https quando ele diz http.
  def esquema_combina?(esquema_da_pagina, esquema)
    esperado = esquema || @esquema_do_chat
    esquema_da_pagina == esperado || (esperado == 'http' && esquema_da_pagina == 'https')
  end

  def host_combina?(host_da_pagina, host)
    return host_da_pagina.end_with?(host.delete_prefix('*')) if host.start_with?('*.')

    host_da_pagina == host
  end

  def porta_combina?(uri, porta)
    return true if porta == '*'
    return uri.port == PORTAS_PADRAO[uri.scheme] if porta.blank?

    uri.port.to_s == porta
  end
end
