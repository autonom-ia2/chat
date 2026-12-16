# #3687 e #3753 (A) — grava no canal o sinal que o Widget::VistoNoSiteService deixou passar pelas travas (no máximo um
# por minuto por canal). Fora do caminho do iframe: um canal travado no banco não atrasa o chat no site do cliente.
class Widget::VistoNoSiteJob < ApplicationJob
  queue_as :low

  def perform(web_widget_id, origem, botao_no_codigo, visto_em)
    web_widget = Channel::WebWidget.find_by(id: web_widget_id)
    return if web_widget.nil? || central_de_ajuda?(web_widget, origem)

    gravar(web_widget, origem, botao_no_codigo, Time.zone.at(visto_em))
    # #3931: só depois de gravar. Se o aviso falhar, o sinal já está no banco, e o job tenta de novo.
    Widget::AvisoDeChatNoAr.new(web_widget, origem).perform
  end

  private

  # Uma observação só: origem, hora e o botão do código daquela origem, numa atualização só e condicional no banco:
  # - um sinal mais velho (o job que falhou e tentou de novo depois) não passa por cima de um mais novo;
  # - sem o botão (SDK antigo), a mesma origem guarda o que já se sabia; outra origem não herda: fica "não sabemos".
  #   O CASE lê os valores de antes da atualização.
  # Só as três colunas do sinal: sem callbacks, sem webhooks e sem avisar todos os painéis da conta. A tela do canal
  # busca o sinal sozinha quando abre e quando a pessoa volta para a aba.
  def gravar(web_widget, origem, botao, quando)
    canal = Channel::WebWidget.where(id: web_widget.id).where('site_last_seen_at IS NULL OR site_last_seen_at <= ?', quando)
    # rubocop:disable Rails/SkipsModelValidations
    if botao.nil?
      canal.update_all([<<~SQL.squish, quando, origem, origem])
        site_last_seen_at = ?,
        site_bubble_in_code = CASE WHEN site_last_seen_origin = ? THEN site_bubble_in_code END,
        site_last_seen_origin = ?
      SQL
    else
      canal.update_all(site_last_seen_at: quando, site_last_seen_origin: origem, site_bubble_in_code: botao)
    end
    # rubocop:enable Rails/SkipsModelValidations
  end

  # A central de ajuda deste chat (portal com domínio próprio) também carrega o chat, sem o botão no código: contar essas
  # visitas trocaria o sinal do site do cliente a cada minuto. O domínio da própria plataforma também fica fora.
  def central_de_ajuda?(web_widget, origem)
    host = URI.parse(origem).host
    DomainHelper.chatwoot_domain?(host) || Portal.exists?(channel_web_widget_id: web_widget.id, custom_domain: host)
  end
end
