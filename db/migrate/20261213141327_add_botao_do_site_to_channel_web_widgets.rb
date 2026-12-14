# #3753 — o botão do chat no site (canto, jeito e texto) passa a ficar no canal, e não só no navegador de quem escolheu e
# no código colado no site. O widget lê daqui quando o código do site não traz a escolha (`window.chatwootSettings`).
# Os valores padrão são os mesmos do SDK hoje (canto direito, botão redondo, sem texto): nenhum site muda com a coluna.
class AddBotaoDoSiteToChannelWebWidgets < ActiveRecord::Migration[7.2]
  def change
    add_column :channel_web_widgets, :bubble_position, :string, default: 'right', null: false
    add_column :channel_web_widgets, :bubble_type, :string, default: 'standard', null: false
    add_column :channel_web_widgets, :launcher_title, :string, default: '', null: false
  end
end
