# #3719 PR 4 (decisão 8): o aviso da plataforma do tipo "Destaque no menu" aponta o agente da oferta e traz o texto do
# botão. Colunas nulas: os outros tipos não usam. Aditiva; o `down` tira as duas colunas (aprovada pelo Rodrigo).
class AddDestaqueNoMenuToPlatformBanners < ActiveRecord::Migration[7.2]
  def up
    add_column :platform_banners, :agente, :string
    add_column :platform_banners, :botao, :string
  end

  def down
    remove_column :platform_banners, :botao
    remove_column :platform_banners, :agente
  end
end
