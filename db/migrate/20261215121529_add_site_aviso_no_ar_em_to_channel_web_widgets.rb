# #3931 — quando o aviso "o chat está no ar" deste canal foi resolvido: saiu no sino, ou o canal foi marcado sem avisar
# (já estava no ar antes do aviso existir, ou a conta não tem a jornada nova). Nulo é "ainda não apareceu no próprio site".
# É o que garante um aviso só: quem grava é um UPDATE condicional (Widget::AvisoDeChatNoAr).
class AddSiteAvisoNoArEmToChannelWebWidgets < ActiveRecord::Migration[7.2]
  def change
    add_column :channel_web_widgets, :site_aviso_no_ar_em, :datetime
  end
end
