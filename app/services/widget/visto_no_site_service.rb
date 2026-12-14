# #3687 e #3753 (A) — o chat do site carregou numa página: avisa o canal onde (só a origem, "https://loja.com.br") e
# quando, e se o código colado lá traz o botão do chat escrito nele. A tela do canal mostra "visto no seu site" e, só aos
# sites com o botão no código, avisa que a escolha do painel pode não mudar o site até colarem o código novo.
#
# Roda no caminho do iframe, a cada página vista: aqui só há o Redis. Duas travas, nesta ordem:
# - por canal (TETO_DO_CANAL): no máximo um sinal por minuto por canal, venha de que origem vier. O token do chat é
#   público, e origens inventadas não multiplicam as escritas;
# - por canal, origem e jeito do código (INTERVALO): a mesma página vista de novo não grava de novo.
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
  def initialize(web_widget:, pagina:, botao:)
    @web_widget = web_widget
    @pagina = pagina
    @botao_no_codigo = BOTAO_NO_CODIGO[botao]
  end

  def perform
    origem = origem_da_pagina
    return if origem.blank? || !pode_abrir_aqui?(origem)
    # O teto do canal primeiro: uma origem nova que perdesse para ele ficaria calada pelos dez minutos da trava dela.
    return unless trava(@web_widget.id.to_s, TETO_DO_CANAL)
    return unless trava("#{@web_widget.id}::#{@botao_no_codigo.inspect}::#{Digest::SHA256.hexdigest(origem)[0, 16]}", INTERVALO)

    Widget::VistoNoSiteJob.perform_later(@web_widget.id, origem, @botao_no_codigo, Time.current.to_i)
  rescue StandardError => e
    Rails.logger.warn("[VistoNoSite] canal #{@web_widget&.id}: #{e.class}")
  end

  private

  def trava(chave, tempo)
    Redis::Alfred.set("WIDGET::VISTO_NO_SITE::#{chave}", 1, nx: true, ex: tempo)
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
  # contar a visita diria que está funcionando. Mesma regra do CSP: o domínio exato, ou "*.loja.com.br" para os de baixo.
  def pode_abrir_aqui?(origem)
    permitidos = @web_widget.allowed_domains.to_s.split(',').map(&:strip).compact_blank
    return true if permitidos.empty?

    host = URI.parse(origem).host
    permitidos.any? { |permitido| mesmo_dominio?(host, permitido) }
  end

  def mesmo_dominio?(host, permitido)
    dominio = permitido.delete_prefix('https://').delete_prefix('http://').split('/').first.to_s.split(':').first.to_s
    return host.end_with?(dominio.delete_prefix('*')) if dominio.start_with?('*.')

    host == dominio
  end
end
