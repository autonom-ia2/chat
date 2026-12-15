# #3930 — abre o site do canal e guarda o que achou para a tela que pediu (Widget::ConferenciaDoSite). Recebe só o canal e o
# pedido: o endereço é sempre o gravado no canal, e não aparece nos argumentos do job nem no log.
# Sem nova tentativa: a tela já seguiu sem o resultado, e ela pede outra conferência quando a pessoa volta do site.
class Widget::ConferirSiteJob < ApplicationJob
  queue_as :low
  sidekiq_options retry: false

  def perform(web_widget_id, pedido)
    web_widget = Channel::WebWidget.find_by(id: web_widget_id)
    return if web_widget.nil?

    conferencia = Widget::ConferenciaDoSite.new(web_widget)
    return unless conferencia.esperando?(pedido)

    # O endereço pode mudar durante a leitura: o resultado vai para a chave do endereço lido, que a tela não consulta mais.
    conferencia.registrar(pedido, Widget::PaginaDoSite.new(web_widget).conferir)
  ensure
    conferencia&.desistir(pedido)
  end
end
