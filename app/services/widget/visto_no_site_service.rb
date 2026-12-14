# #3687 e #3753 (A) — o chat do site carregou numa página: guarda no canal onde (só a origem, "https://loja.com.br") e
# quando, e se o código colado lá traz o botão do chat escrito nele. A tela do canal mostra "visto no seu site" e, só aos
# sites com o botão no código, avisa que a escolha do painel não muda o site até colarem o código novo.
#
# Cada página vista carrega o chat: grava no máximo uma vez a cada INTERVALO por canal, origem e jeito do código, com a
# trava no Redis. O endereço completo da página nunca é guardado (pode trazer dado do visitante); só a origem.
# É um sinal: falhar aqui nunca pode derrubar o chat no site do cliente.
class Widget::VistoNoSiteService
  INTERVALO = 10.minutes
  # O que o SDK manda em `cw_bubble`: o código do site traz o botão escrito (`code`) ou deixa o canal decidir (`channel`).
  # Sem o parâmetro (SDK antigo em cache, janela solta do chat), o botão fica como estava.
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
    return if origem.blank?
    # A trava vem antes de qualquer consulta ao banco: cada página vista passa por aqui.
    return unless Redis::Alfred.set(chave(origem), 1, nx: true, ex: INTERVALO)
    return if central_de_ajuda?(origem)

    campos = { site_last_seen_at: Time.current, site_last_seen_origin: origem }
    campos[:site_bubble_in_code] = @botao_no_codigo unless @botao_no_codigo.nil?
    @web_widget.update_columns(campos) # rubocop:disable Rails/SkipsModelValidations
    # Sem callbacks, a lista de canais do painel (guardada no navegador pela chave da conta) não saberia da visita.
    @web_widget.account.update_cache_key('inbox')
  rescue StandardError => e
    Rails.logger.warn("[VistoNoSite] canal #{@web_widget&.id}: #{e.class}")
  end

  private

  def origem_da_pagina
    uri = URI.parse(@pagina.to_s)
    return unless PORTAS_PADRAO.key?(uri.scheme) && uri.host.present?

    origem = "#{uri.scheme}://#{uri.host}"
    origem += ":#{uri.port}" unless uri.port == PORTAS_PADRAO[uri.scheme]
    origem if origem.length <= TAMANHO_MAXIMO
  rescue URI::InvalidURIError
    nil
  end

  # A central de ajuda da própria plataforma também carrega o chat do canal, sem o botão no código: contar essas visitas
  # trocaria o sinal do site do cliente a cada dez minutos.
  def central_de_ajuda?(origem)
    host = URI.parse(origem).host
    DomainHelper.chatwoot_domain?(host) || Portal.exists?(custom_domain: host)
  end

  def chave(origem)
    "WIDGET::VISTO_NO_SITE::#{@web_widget.id}::#{@botao_no_codigo.inspect}::#{Digest::SHA256.hexdigest(origem)[0, 16]}"
  end
end
