# #3687 e #3753 (A) — grava no canal o sinal que o Widget::VistoNoSiteService deixou passar pelas travas (no máximo um
# por minuto por canal). Fora do caminho do iframe: um canal travado no banco não atrasa o chat no site do cliente.
class Widget::VistoNoSiteJob < ApplicationJob
  queue_as :low

  def perform(web_widget_id, origem, botao_no_codigo, visto_em)
    web_widget = Channel::WebWidget.find_by(id: web_widget_id)
    return if web_widget.nil? || central_de_ajuda?(web_widget, origem)

    # Uma observação só: origem, hora e o botão do código daquela origem. Outra origem sem o botão (SDK antigo) não
    # herda o botão da anterior: fica "não sabemos".
    botao = botao_no_codigo
    botao = web_widget.site_bubble_in_code if botao.nil? && origem == web_widget.site_last_seen_origin
    # Só as três colunas do sinal: sem callbacks, sem webhooks e sem avisar todos os painéis da conta. A tela do canal
    # busca o sinal sozinha quando abre e quando a pessoa volta para a aba.
    web_widget.update_columns( # rubocop:disable Rails/SkipsModelValidations
      site_last_seen_at: Time.zone.at(visto_em), site_last_seen_origin: origem, site_bubble_in_code: botao
    )
  end

  private

  # A central de ajuda deste chat (portal com domínio próprio) também carrega o chat, sem o botão no código: contar essas
  # visitas trocaria o sinal do site do cliente a cada minuto. O domínio da própria plataforma também fica fora.
  def central_de_ajuda?(web_widget, origem)
    host = URI.parse(origem).host
    DomainHelper.chatwoot_domain?(host) || Portal.exists?(channel_web_widget_id: web_widget.id, custom_domain: host)
  end
end
