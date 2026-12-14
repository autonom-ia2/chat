# #3687 e #3753 (A) — o chat do site avisa o servidor quando carrega numa página: onde (só a origem, "https://loja.com.br")
# e quando, e se o código colado no site traz o botão do chat escrito nele (`window.chatwootSettings`). A tela do canal usa
# isso para dizer "visto no seu site" e para avisar, só a esses sites, que a escolha do botão no painel não muda o site.
# Tudo nulo até a primeira carga depois do deploy: nulo é "ainda não sabemos", nunca "não está no site".
class AddSinalDoSiteToChannelWebWidgets < ActiveRecord::Migration[7.2]
  def change
    add_column :channel_web_widgets, :site_last_seen_at, :datetime
    add_column :channel_web_widgets, :site_last_seen_origin, :string
    # Três estados de propósito: nulo é "não sabemos" (SDK antigo, nenhuma visita), diferente de false.
    add_column :channel_web_widgets, :site_bubble_in_code, :boolean # rubocop:disable Rails/ThreeStateBooleanColumn
  end
end
